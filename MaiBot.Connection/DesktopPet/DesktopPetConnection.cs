using System;
using System.Buffers;
using System.Buffers.Text;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Net.Http;
using System.Net.WebSockets;
using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Json.Serialization;
using System.Threading;
using System.Threading.Channels;
using System.Threading.Tasks;
using MaiBot.Connection.Host;

namespace MaiBot.Connection.DesktopPet;

public enum PetConnectionState
{
	Connecting,
	Ready,
	Reconnecting,
	LoginRequired,
	Rejected
}

public sealed record ChatReceipt(string RequestId, string MessageId);

public sealed record DesktopPetApplication(
	[property: JsonPropertyName("process")] string Process,
	[property: JsonPropertyName("title")] string Title);

public sealed record DesktopPetCommandResult(object? Result = null, string? Error = null)
{
	internal sealed record ScreenCapturePayload(byte[] Png, DateTimeOffset CapturedAt);
	internal sealed record ScreenCaptureUtf8Payload(ReadOnlyMemory<byte> Base64Utf8, DateTimeOffset CapturedAt);

	public static DesktopPetCommandResult ScreenCapture(byte[] png, DateTimeOffset capturedAt) =>
		new(new ScreenCapturePayload(png, capturedAt));

	public static DesktopPetCommandResult ScreenCaptureBase64Utf8(ReadOnlyMemory<byte> base64Utf8,
		DateTimeOffset capturedAt) =>
		new(new ScreenCaptureUtf8Payload(base64Utf8, capturedAt));

	public static DesktopPetCommandResult Applications(IReadOnlyList<DesktopPetApplication> items) =>
		new(new { items });
}

public sealed class DesktopPetConnection
{
	private const int ProtocolVersion = 1;
	internal const int MaxFrameBytes = 4 * 1024 * 1024;
	internal const int MaxChatRunes = 10_000;
	internal const int InboundChannelCapacity = 8;
	internal const int DefaultOutboundCapacity = 16;
	private const int ReceiveBufferBytes = 16 * 1024;
	private const int MaxRetainedMessageBufferBytes = 256 * 1024;
	private static readonly TimeSpan DefaultWriteEnqueueTimeout = TimeSpan.FromSeconds(10);
	private static readonly TimeSpan PreviousSessionRetryWindow = TimeSpan.FromSeconds(8);
	private static readonly TimeSpan PreviousSessionRetryDelay = TimeSpan.FromMilliseconds(500);
	private static readonly JsonWriterOptions RelaxedJsonWriterOptions = new()
	{
		Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping
	};

	private readonly MaiBotHostClient _host;
	private readonly string _clientId;
	private readonly string _path;
	private readonly int _outboundCapacity;
	private readonly TimeSpan _writeEnqueueTimeout;
	private Session? _session;

	internal int PendingCommandCount => Volatile.Read(ref _session)?.Inbound.Reader.Count ?? 0;

	private sealed class Session
	{
		private readonly TimeSpan _enqueueTimeout;

		public string Id { get; }
		public Channel<JsonDocument> Inbound { get; } = Channel.CreateBounded<JsonDocument>(
			new BoundedChannelOptions(InboundChannelCapacity) { SingleReader = true, SingleWriter = true });
		public Channel<byte[]> Outbound { get; }
		public CancellationToken ClosedToken { get; }

		public Session(string id, int outboundCapacity, TimeSpan enqueueTimeout, CancellationToken closedToken)
		{
			Id = id;
			_enqueueTimeout = enqueueTimeout;
			ClosedToken = closedToken;
			Outbound = Channel.CreateBounded<byte[]>(new BoundedChannelOptions(outboundCapacity)
			{
				SingleReader = true,
				SingleWriter = false,
				FullMode = BoundedChannelFullMode.Wait
			});
		}

		public Task EnqueueAsync(object payload, CancellationToken callerToken)
		{
			callerToken.ThrowIfCancellationRequested();
			return EnqueueBytesAsync(JsonSerializer.SerializeToUtf8Bytes(payload), callerToken);
		}

		public async Task EnqueueBytesAsync(byte[] frame, CancellationToken callerToken)
		{
			callerToken.ThrowIfCancellationRequested();
			using var linked = CancellationTokenSource.CreateLinkedTokenSource(callerToken, ClosedToken);
			linked.CancelAfter(_enqueueTimeout);
			try
			{
				await Outbound.Writer.WriteAsync(frame, linked.Token).ConfigureAwait(false);
			}
			catch (ChannelClosedException)
			{
				throw new IOException("桌宠连接已关闭");
			}
			catch (OperationCanceledException) when (ClosedToken.IsCancellationRequested && !callerToken.IsCancellationRequested)
			{
				throw new IOException("桌宠连接已关闭");
			}
			catch (OperationCanceledException) when (!callerToken.IsCancellationRequested)
			{
				throw new TimeoutException("桌宠发送队列已满");
			}
		}

		public void Close() => Outbound.Writer.TryComplete();
	}

	private sealed class ProtocolException(string message, WebSocketCloseStatus? closeStatus = null,
		string? errorCode = null) : Exception(message)
	{
		public WebSocketCloseStatus? CloseStatus { get; } = closeStatus;
		public string? ErrorCode { get; } = errorCode;
	}

	public DesktopPetConnection(MaiBotHostClient host, BotInstance bot, string clientId)
		: this(host, bot, clientId, DefaultOutboundCapacity, DefaultWriteEnqueueTimeout)
	{
	}

	internal DesktopPetConnection(MaiBotHostClient host, BotInstance bot, string clientId,
		int outboundCapacity, TimeSpan writeEnqueueTimeout)
	{
		ArgumentNullException.ThrowIfNull(host);
		ArgumentNullException.ThrowIfNull(bot);
		if (!Guid.TryParseExact(bot.Id, "N", out _) || !Guid.TryParseExact(clientId, "N", out _))
			throw new ArgumentException("Bot 和桌宠客户端 ID 必须是无连字符的 UUID");
		if (outboundCapacity < 1)
			throw new ArgumentOutOfRangeException(nameof(outboundCapacity));
		_host = host;
		_clientId = clientId;
		_path = $"api/host/bots/{bot.Id}/proxy/api/webui/desktop-pet/remote";
		_outboundCapacity = outboundCapacity;
		_writeEnqueueTimeout = writeEnqueueTimeout;
	}

	public async Task RunAsync(Action<PetConnectionState, string> update,
		Func<JsonElement, CancellationToken, Task<DesktopPetCommandResult>> dispatch, CancellationToken cancellationToken,
		bool screenReadAllowed = false, bool waitForPreviousSession = false)
	{
		var retry = 1;
		var started = Stopwatch.GetTimestamp();
		while (!cancellationToken.IsCancellationRequested)
		{
			Exception? failure = null;
			var fastSessionRetry = false;
			using var socket = _host.CreateSocket();
			CancellationTokenSource? sessionLifetime = null;
			Session? currentSession = null;
			try
			{
				update(PetConnectionState.Connecting, "正在连接 MaiBot");
				var recvBuffer = new byte[ReceiveBufferBytes];
				using var messageBuffer = new MemoryStream(ReceiveBufferBytes);

				using var handshake = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
				handshake.CancelAfter(TimeSpan.FromSeconds(15));
				var handshakeToken = handshake.Token;
				await socket.ConnectAsync(_host.GetSocketAddress(_path + "/ws"), handshakeToken).ConfigureAwait(false);
				await SendRawAsync(socket, JsonSerializer.SerializeToUtf8Bytes(new
				{
					type = "hello",
					version = ProtocolVersion,
					client_id = _clientId,
					capabilities = new { screen_read = screenReadAllowed }
				}), handshakeToken).ConfigureAwait(false);

				string id;
				int interval;
				int timeout;
				using (var helloDoc = await ReadDocumentAsync(socket, recvBuffer, messageBuffer, handshakeToken)
					.ConfigureAwait(false))
				{
					var hello = helloDoc.RootElement;
					RequireStage(hello, "hello");
					id = MaiBotHostClient.StringField(hello, "connection_id");
					interval = Integer(hello, "heartbeat_interval");
					timeout = Integer(hello, "heartbeat_timeout");
					if (!MaiBotHostClient.IsValidConnectionId(id) ||
						interval is < 1 or > 60 || timeout < interval * 2 || timeout > 300)
						throw new ProtocolException("MaiBot 返回了无效的连接参数");
				}

				await SendRawAsync(socket, JsonSerializer.SerializeToUtf8Bytes(new { type = "ready" }), handshakeToken)
					.ConfigureAwait(false);
				using (var readyDoc = await ReadDocumentAsync(socket, recvBuffer, messageBuffer, handshakeToken)
					.ConfigureAwait(false))
				{
					RequireStage(readyDoc.RootElement, "ready");
				}

				sessionLifetime = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
				currentSession = new Session(id, _outboundCapacity, _writeEnqueueTimeout, sessionLifetime.Token);
				Volatile.Write(ref _session, currentSession);
				retry = 1;
				waitForPreviousSession = false;
				update(PetConnectionState.Ready, "已连接");
				await RunSessionAsync(socket, currentSession, sessionLifetime, recvBuffer, messageBuffer,
					interval, timeout, dispatch).ConfigureAwait(false);
			}
			catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested)
			{
				await TryCloseGracefullyAsync(socket).ConfigureAwait(false);
				return;
			}
			catch (UnauthorizedAccessException exception)
			{
				update(PetConnectionState.LoginRequired, exception.Message);
				return;
			}
			catch (ProtocolException exception) when (waitForPreviousSession &&
				IsPreviousSessionConflict(exception) &&
				Stopwatch.GetElapsedTime(started) < PreviousSessionRetryWindow)
			{
				failure = exception;
				fastSessionRetry = true;
			}
			catch (Exception exception) when (exception is ProtocolException or JsonException)
			{
				update(PetConnectionState.Rejected, exception.Message);
				return;
			}
			catch (Exception exception) when (exception is WebSocketException or IOException or
				TimeoutException or OperationCanceledException)
			{
				failure = exception;
			}
			finally
			{
				if (currentSession is not null)
				{
					Interlocked.CompareExchange(ref _session, null, currentSession);
					currentSession.Close();
				}
				sessionLifetime?.Cancel();
				sessionLifetime?.Dispose();
			}

			if (cancellationToken.IsCancellationRequested)
			{
				await TryCloseGracefullyAsync(socket).ConfigureAwait(false);
				return;
			}

			var reason = failure is OperationCanceledException ? "连接超时" : failure?.Message ?? "连接已关闭";
			if (fastSessionRetry)
			{
				var remaining = PreviousSessionRetryWindow - Stopwatch.GetElapsedTime(started);
				var delay = remaining > PreviousSessionRetryDelay
					? PreviousSessionRetryDelay
					: (remaining > TimeSpan.Zero ? remaining : TimeSpan.FromMilliseconds(100));
				update(PetConnectionState.Reconnecting, $"{reason} · 正在重试");
				try
				{
					await Task.Delay(delay, cancellationToken).ConfigureAwait(false);
				}
				catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested)
				{
					return;
				}
				continue;
			}

			update(PetConnectionState.Reconnecting, $"{reason} · {retry} 秒后重连");
			try
			{
				await Task.Delay(TimeSpan.FromSeconds(retry), cancellationToken).ConfigureAwait(false);
			}
			catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested)
			{
				return;
			}
			retry = Math.Min(30, retry * 2);
		}
	}

	public Task RequestHistoryAsync(CancellationToken cancellationToken) =>
		SendEventAsync(new
		{
			type = "history",
			request_id = Guid.NewGuid().ToString("N"),
			cursors = new Dictionary<string, long>()
		}, cancellationToken);

	public Task NotifyClickAsync(CancellationToken cancellationToken) =>
		SendEventAsync(new { type = "clicked" }, cancellationToken);

	public Task RequestScreenReadAsync(CancellationToken cancellationToken) =>
		SendEventAsync(new { type = "screen_action", action = "read" }, cancellationToken);

	public async Task<ChatReceipt> SendChatAsync(string text, CancellationToken cancellationToken)
	{
		var session = Volatile.Read(ref _session) ?? throw new InvalidOperationException("桌宠连接尚未就绪");
		text = (text ?? "").Trim();
		var runeCount = CountRunes(text);
		if (runeCount is 0 or > MaxChatRunes)
			throw new ArgumentException("请输入 1 至 10000 字的消息");
		var requestId = Guid.NewGuid().ToString("N");
		var result = await _host.RequestAsync(HttpMethod.Post, $"{_path}/chat/{requestId}",
			new { text, images = Array.Empty<object>() }, session.Id, cancellationToken).ConfigureAwait(false);
		var messageId = MaiBotHostClient.StringField(result, "message_id");
		var echoedRequestId = MaiBotHostClient.StringField(result, "request_id");
		if (!MaiBotHostClient.IsTrue(result, "accepted") ||
			string.IsNullOrWhiteSpace(messageId) ||
			!string.Equals(echoedRequestId, requestId, StringComparison.Ordinal))
			throw new InvalidDataException("MaiBot 未确认这条消息");
		return new ChatReceipt(requestId, messageId);
	}

	internal static int CountRunes(string text)
	{
		var count = 0;
		foreach (var _ in text.EnumerateRunes())
			count++;
		return count;
	}

	internal static byte[] SerializeAck(string id, DesktopPetCommandResult response)
	{
		if (response.Error is { } error)
			return JsonSerializer.SerializeToUtf8Bytes(new { type = "ack", id, error });

		if (response.Result is DesktopPetCommandResult.ScreenCapturePayload shot)
		{
			var capacity = Base64.GetMaxEncodedToUtf8Length(shot.Png.Length) + id.Length * 3 + 128;
			var buffer = new ArrayBufferWriter<byte>(capacity);
			using (var writer = new Utf8JsonWriter(buffer))
			{
				writer.WriteStartObject();
				writer.WriteString("type", "ack");
				writer.WriteString("id", id);
				writer.WritePropertyName("result");
				writer.WriteStartObject();
				writer.WriteBase64String("base64", shot.Png);
				writer.WriteString("captured_at", shot.CapturedAt);
				writer.WriteEndObject();
				writer.WriteEndObject();
			}
			return buffer.WrittenSpan.ToArray();
		}

		if (response.Result is DesktopPetCommandResult.ScreenCaptureUtf8Payload shotUtf8)
		{
			var capacity = shotUtf8.Base64Utf8.Length + id.Length * 3 + 128;
			var buffer = new ArrayBufferWriter<byte>(capacity);
			using (var writer = new Utf8JsonWriter(buffer, RelaxedJsonWriterOptions))
			{
				writer.WriteStartObject();
				writer.WriteString("type", "ack");
				writer.WriteString("id", id);
				writer.WritePropertyName("result");
				writer.WriteStartObject();
				writer.WriteString("base64", shotUtf8.Base64Utf8.Span);
				writer.WriteString("captured_at", shotUtf8.CapturedAt);
				writer.WriteEndObject();
				writer.WriteEndObject();
			}
			return buffer.WrittenSpan.ToArray();
		}

		return JsonSerializer.SerializeToUtf8Bytes(new { type = "ack", id, result = response.Result ?? new { } });
	}

	private Task SendEventAsync(object message, CancellationToken cancellationToken)
	{
		var session = Volatile.Read(ref _session) ?? throw new InvalidOperationException("桌宠连接尚未就绪");
		return session.EnqueueAsync(message, cancellationToken);
	}

	private static async Task RunSessionAsync(ClientWebSocket socket, Session session,
		CancellationTokenSource sessionLifetime, byte[] recvBuffer, MemoryStream messageBuffer,
		int interval, int timeout, Func<JsonElement, CancellationToken, Task<DesktopPetCommandResult>> dispatch)
	{
		var token = sessionLifetime.Token;
		var queue = session.Inbound;
		var lastPong = Stopwatch.GetTimestamp();

		async Task ReceiveAsync()
		{
			while (!token.IsCancellationRequested)
			{
				var document = await ReadDocumentAsync(socket, recvBuffer, messageBuffer, token).ConfigureAwait(false);
				var root = document.RootElement;
				var type = MaiBotHostClient.StringField(root, "type");
				if (type == "pong")
				{
					Interlocked.Exchange(ref lastPong, Stopwatch.GetTimestamp());
					document.Dispose();
					continue;
				}
				if (type.Length == 0 || MaiBotHostClient.StringField(root, "id").Length is 0 or > 128)
				{
					document.Dispose();
					throw new ProtocolException("收到不完整的桌宠指令");
				}
				if (!queue.Writer.TryWrite(document))
				{
					document.Dispose();
					throw new IOException("桌宠指令积压过多");
				}
			}
		}

		async Task RejectOverflowAsync()
		{
			await foreach (var id in busy.Reader.ReadAllAsync(token).ConfigureAwait(false))
				await SendAsync(socket, new { type = "ack", id, error = "桌宠繁忙，请稍后重试" }, token)
					.ConfigureAwait(false);
		}

		async Task HeartbeatAsync()
		{
			using var timer = new PeriodicTimer(TimeSpan.FromSeconds(interval));
			while (await timer.WaitForNextTickAsync(token).ConfigureAwait(false))
			{
				if (Stopwatch.GetElapsedTime(Interlocked.Read(ref lastPong)).TotalSeconds >= timeout)
					throw new TimeoutException("MaiBot 心跳超时");
				await session.EnqueueAsync(new { type = "ping" }, token).ConfigureAwait(false);
			}
		}

		async Task DispatchAsync()
		{
			await foreach (var document in queue.Reader.ReadAllAsync(token).ConfigureAwait(false))
			{
				using (document)
				{
					var command = document.RootElement;
					var id = MaiBotHostClient.StringField(command, "id");
					using var dispatchCts = CancellationTokenSource.CreateLinkedTokenSource(token);
					dispatchCts.CancelAfter(TimeSpan.FromSeconds(25));
					DesktopPetCommandResult response;
					try
					{
						response = await dispatch(command, dispatchCts.Token)
							.WaitAsync(TimeSpan.FromSeconds(25), token)
							.ConfigureAwait(false);
					}
					catch (OperationCanceledException) when (!token.IsCancellationRequested)
					{
						throw new TimeoutException("桌宠指令处理超时");
					}
					var ackFrame = SerializeAck(id, response);
					await session.EnqueueBytesAsync(ackFrame, token).ConfigureAwait(false);
				}
			}
		}

		async Task WriteLoopAsync()
		{
			await foreach (var frame in session.Outbound.Reader.ReadAllAsync(token).ConfigureAwait(false))
			{
				await SendRawAsync(socket, frame, token).ConfigureAwait(false);
			}
		}

		var tasks = new[] { ReceiveAsync(), HeartbeatAsync(), DispatchAsync(), WriteLoopAsync() };
		var finished = await Task.WhenAny(tasks).ConfigureAwait(false);
		sessionLifetime.Cancel();
		queue.Writer.TryComplete();
		session.Close();
		await Task.WhenAll(tasks).ConfigureAwait(ConfigureAwaitOptions.SuppressThrowing);
		while (queue.Reader.TryRead(out var leftover))
			leftover.Dispose();
		await finished.ConfigureAwait(false);
	}

	private static async Task SendRawAsync(ClientWebSocket socket, byte[] frame, CancellationToken sessionToken)
	{
		using var limit = CancellationTokenSource.CreateLinkedTokenSource(sessionToken);
		limit.CancelAfter(TimeSpan.FromSeconds(10));
		try
		{
			await socket.SendAsync(new ArraySegment<byte>(frame), WebSocketMessageType.Text, true, limit.Token)
				.ConfigureAwait(false);
		}
		catch (OperationCanceledException) when (!sessionToken.IsCancellationRequested)
		{
			throw new TimeoutException("发送桌宠消息超时");
		}
	}

	private static async Task TryCloseGracefullyAsync(ClientWebSocket socket)
	{
		if (socket.State is not (WebSocketState.Open or WebSocketState.CloseReceived))
			return;
		try
		{
			using var closeTimeout = new CancellationTokenSource(TimeSpan.FromSeconds(2));
			await socket.CloseOutputAsync(WebSocketCloseStatus.NormalClosure, "closing", closeTimeout.Token)
				.ConfigureAwait(false);
		}
		catch
		{
			// Best-effort graceful close on cancellation.
		}
	}

	private static async Task<JsonDocument> ReadDocumentAsync(ClientWebSocket socket, byte[] buffer,
		MemoryStream message, CancellationToken cancellationToken)
	{
		message.SetLength(0);
		message.Position = 0;
		if (message.Capacity > MaxRetainedMessageBufferBytes)
			message.Capacity = ReceiveBufferBytes;

		WebSocketReceiveResult part;
		do
		{
			part = await socket.ReceiveAsync(new ArraySegment<byte>(buffer), cancellationToken).ConfigureAwait(false);
			if (part.MessageType == WebSocketMessageType.Close)
			{
				if ((int?)part.CloseStatus == 4001)
					throw new UnauthorizedAccessException("WebUI 会话已过期，请重新登录");
				if (part.CloseStatus == WebSocketCloseStatus.PolicyViolation)
					throw new ProtocolException(
						part.CloseStatusDescription is { Length: > 0 } description
							? description
							: "MaiBot 拒绝了桌宠连接",
						part.CloseStatus);
				throw new IOException(part.CloseStatusDescription is { Length: > 0 } reason ? reason : "连接已关闭");
			}
			if (part.MessageType != WebSocketMessageType.Text || message.Length + part.Count > MaxFrameBytes)
				throw new ProtocolException("MaiBot 返回了不支持或过大的桌宠消息");
			message.Write(buffer, 0, part.Count);
		} while (!part.EndOfMessage);

		// Parse the stream so each queued document owns its bytes while the next frame reuses message.
		message.Position = 0;
		var document = JsonDocument.Parse(message);
		try
		{
			var root = document.RootElement;
			if (root.ValueKind != JsonValueKind.Object)
				throw new ProtocolException("MaiBot 返回了无效的桌宠消息");
			if (MaiBotHostClient.StringField(root, "type") == "error")
			{
				var errorMessage = MaiBotHostClient.StringField(root, "error");
				var errorCode = MaiBotHostClient.StringField(root, "code");
				throw new ProtocolException(
					errorMessage.Length > 0 ? errorMessage : "MaiBot 拒绝了桌宠连接",
					errorCode: errorCode.Length > 0 ? errorCode : null);
			}
			return document;
		}
		catch
		{
			document.Dispose();
			throw;
		}
	}

	private static bool IsPreviousSessionConflict(ProtocolException exception) =>
		exception.CloseStatus == WebSocketCloseStatus.PolicyViolation ||
		string.Equals(exception.ErrorCode, "session_exists", StringComparison.OrdinalIgnoreCase) ||
		string.Equals(exception.ErrorCode, "already_connected", StringComparison.OrdinalIgnoreCase) ||
		exception.Message == "已有桌宠连接，请先关闭原客户端";

	private static void RequireStage(JsonElement message, string expected)
	{
		if (MaiBotHostClient.StringField(message, "type") != expected || Integer(message, "version") != ProtocolVersion)
			throw new ProtocolException("MaiBot 远端桌宠协议版本不兼容");
	}

	private static int Integer(JsonElement root, string name) =>
		root.TryGetProperty(name, out var value) && value.ValueKind == JsonValueKind.Number &&
		value.TryGetInt32(out var number) ? number : 0;
}
