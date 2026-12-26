using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Net.Http;
using System.Net.WebSockets;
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
	public static DesktopPetCommandResult ScreenCapture(byte[] png, DateTimeOffset capturedAt) =>
		new(new { base64 = png, captured_at = capturedAt });

	public static DesktopPetCommandResult Applications(IReadOnlyList<DesktopPetApplication> items) =>
		new(new { items });
}

public sealed class DesktopPetConnection
{
	private const int ProtocolVersion = 1;
	public const int MaxChatLength = 10000;
	private const int MaxFrameBytes = 64 * 1024 * 1024;
	private readonly MaiBotHostClient _host;
	private readonly string _clientId;
	private readonly string _path;
	private readonly SemaphoreSlim _writeLock = new(1);
	private volatile Session? _session;

	private sealed record Session(ClientWebSocket Socket, string Id);
	private sealed class ProtocolException(string message) : Exception(message);

	public DesktopPetConnection(MaiBotHostClient host, BotInstance bot, string clientId)
	{
		if (!Guid.TryParseExact(bot.Id, "N", out _) || !Guid.TryParseExact(clientId, "N", out _))
			throw new ArgumentException("Bot 和桌宠客户端 ID 必须是无连字符的 UUID");
		_host = host;
		_clientId = clientId;
		_path = $"api/host/bots/{bot.Id}/proxy/api/webui/desktop-pet/remote";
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
			long? readyAt = null;
			try
			{
				update(PetConnectionState.Connecting, "正在连接 MaiBot");
				using var socket = _host.CreateSocket();
				using var handshake = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
				handshake.CancelAfter(TimeSpan.FromSeconds(15));
				var token = handshake.Token;
				await socket.ConnectAsync(_host.GetSocketAddress(_path + "/ws"), token).ConfigureAwait(false);
				await SendAsync(socket, new
				{
					type = "hello", version = ProtocolVersion, client_id = _clientId,
					capabilities = new { screen_read = screenReadAllowed }
				}, token).ConfigureAwait(false);

				var (hello, _) = await ReadAsync(socket, token).ConfigureAwait(false);
				RequireStage(hello, "hello");
				var id = MaiBotHostClient.StringField(hello, "connection_id");
				var interval = Integer(hello, "heartbeat_interval");
				var timeout = Integer(hello, "heartbeat_timeout");
				if (id.Length is 0 or > 128 || interval is < 1 or > 60 || timeout < interval * 2 || timeout > 300)
					throw new ProtocolException("MaiBot 返回了无效的连接参数");

				await SendAsync(socket, new { type = "ready" }, token).ConfigureAwait(false);
				var (ready, _) = await ReadAsync(socket, token).ConfigureAwait(false);
				RequireStage(ready, "ready");
				_session = new Session(socket, id);
				readyAt = Stopwatch.GetTimestamp();
				waitForPreviousSession = false;
				update(PetConnectionState.Ready, "已连接");
				await RunSessionAsync(socket, interval, timeout, dispatch, cancellationToken).ConfigureAwait(false);
			}
			catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested)
			{
				return;
			}
			catch (UnauthorizedAccessException exception)
			{
				update(PetConnectionState.LoginRequired, exception.Message);
				return;
			}
			catch (ProtocolException exception) when (waitForPreviousSession &&
				exception.Message == "已有桌宠连接，请先关闭原客户端" &&
				Stopwatch.GetElapsedTime(started) < TimeSpan.FromSeconds(8))
			{
				failure = exception;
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
				_session = null;
			}

			if (cancellationToken.IsCancellationRequested)
				return;
			if (readyAt is { } since && Stopwatch.GetElapsedTime(since) >= TimeSpan.FromSeconds(30))
				retry = 1;
			var reason = failure is OperationCanceledException ? "连接超时" : failure?.Message ?? "连接已关闭";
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
			cursors = new System.Collections.Generic.Dictionary<string, long>()
		}, cancellationToken);

	public Task NotifyClickAsync(CancellationToken cancellationToken) =>
		SendEventAsync(new { type = "clicked" }, cancellationToken);

	public Task RequestScreenReadAsync(CancellationToken cancellationToken) =>
		SendEventAsync(new { type = "screen_action", action = "read" }, cancellationToken);

	public async Task<ChatReceipt> SendChatAsync(string text, CancellationToken cancellationToken)
	{
		var session = _session ?? throw new InvalidOperationException("桌宠连接尚未就绪");
		text = text.Trim();
		if (text.Length is 0 or > MaxChatLength)
			throw new ArgumentException($"请输入 1 至 {MaxChatLength} 个 UTF-16 代码单元的消息");
		var requestId = Guid.NewGuid().ToString("N");
		var result = await _host.RequestAsync(HttpMethod.Post, $"{_path}/chat/{requestId}",
			new { text, images = Array.Empty<object>() }, session.Id, cancellationToken).ConfigureAwait(false);
		var messageId = MaiBotHostClient.StringField(result, "message_id");
		if (!MaiBotHostClient.IsTrue(result, "accepted") || messageId.Length == 0 ||
			MaiBotHostClient.StringField(result, "request_id") != requestId)
			throw new InvalidDataException("MaiBot 未确认这条消息");
		return new ChatReceipt(requestId, messageId);
	}

	private Task SendEventAsync(object message, CancellationToken cancellationToken)
	{
		var session = _session ?? throw new InvalidOperationException("桌宠连接尚未就绪");
		return SendAsync(session.Socket, message, cancellationToken);
	}

	private async Task RunSessionAsync(ClientWebSocket socket, int interval, int timeout,
		Func<JsonElement, CancellationToken, Task<DesktopPetCommandResult>> dispatch, CancellationToken cancellationToken)
	{
		using var lifetime = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
		var token = lifetime.Token;
		var queuedBytes = 0;
		var queue = Channel.CreateBounded<(JsonElement Command, int Bytes)>(new BoundedChannelOptions(32)
		{
			SingleReader = true, SingleWriter = true
		});
		var busy = Channel.CreateBounded<string>(new BoundedChannelOptions(1024)
		{
			SingleReader = true, SingleWriter = true
		});
		var lastPong = Stopwatch.GetTimestamp();

		async Task ReceiveAsync()
		{
			while (!token.IsCancellationRequested)
			{
				var (command, bytes) = await ReadAsync(socket, token).ConfigureAwait(false);
				var type = MaiBotHostClient.StringField(command, "type");
				if (type == "pong")
				{
					Interlocked.Exchange(ref lastPong, Stopwatch.GetTimestamp());
					continue;
				}
				var id = MaiBotHostClient.StringField(command, "id");
				if (type.Length == 0 || id.Length is 0 or > 128)
					throw new ProtocolException("收到不完整的桌宠指令");
				// Never wait for UI work or socket writes while pongs are waiting to be read.
				if (Interlocked.Add(ref queuedBytes, bytes) <= MaxFrameBytes && queue.Writer.TryWrite((command, bytes)))
					continue;
				Interlocked.Add(ref queuedBytes, -bytes);
				if (!busy.Writer.TryWrite(id))
					throw new IOException("桌宠繁忙，无法及时返回指令确认");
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
				await SendAsync(socket, new { type = "ping" }, token).ConfigureAwait(false);
			}
		}

		async Task DispatchAsync()
		{
			await foreach (var (command, bytes) in queue.Reader.ReadAllAsync(token).ConfigureAwait(false))
			{
				Interlocked.Add(ref queuedBytes, -bytes);
				var id = MaiBotHostClient.StringField(command, "id");
				var response = await dispatch(command, token).WaitAsync(TimeSpan.FromSeconds(25), token).ConfigureAwait(false);
				if (response.Error is { } error)
					await SendAsync(socket, new { type = "ack", id, error }, token).ConfigureAwait(false);
				else
					await SendAsync(socket, new { type = "ack", id, result = response.Result ?? new { } }, token)
						.ConfigureAwait(false);
			}
		}

		var tasks = new[] { ReceiveAsync(), HeartbeatAsync(), DispatchAsync(), RejectOverflowAsync() };
		var finished = await Task.WhenAny(tasks).ConfigureAwait(false);
		lifetime.Cancel();
		queue.Writer.TryComplete();
		busy.Writer.TryComplete();
		await Task.WhenAll(tasks).ConfigureAwait(ConfigureAwaitOptions.SuppressThrowing);
		await finished.ConfigureAwait(false);
	}

	private async Task SendAsync(ClientWebSocket socket, object payload, CancellationToken cancellationToken)
	{
		using var limit = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
		limit.CancelAfter(TimeSpan.FromSeconds(10));
		await _writeLock.WaitAsync(limit.Token).ConfigureAwait(false);
		try
		{
			limit.Token.ThrowIfCancellationRequested();
			var bytes = JsonSerializer.SerializeToUtf8Bytes(payload);
			limit.Token.ThrowIfCancellationRequested();
			await socket.SendAsync(bytes, WebSocketMessageType.Text, true, limit.Token).ConfigureAwait(false);
		}
		finally
		{
			_writeLock.Release();
		}
	}

	private static async Task<(JsonElement Command, int Bytes)> ReadAsync(ClientWebSocket socket, CancellationToken cancellationToken)
	{
		using var message = new MemoryStream();
		var buffer = new byte[16 * 1024];
		WebSocketReceiveResult part;
		do
		{
			part = await socket.ReceiveAsync(new ArraySegment<byte>(buffer), cancellationToken).ConfigureAwait(false);
			if (part.MessageType == WebSocketMessageType.Close)
			{
				if ((int?)part.CloseStatus == 4001)
					throw new UnauthorizedAccessException("WebUI 会话已过期，请重新登录");
				if (part.CloseStatus == WebSocketCloseStatus.PolicyViolation)
					throw new ProtocolException(part.CloseStatusDescription ?? "MaiBot 拒绝了桌宠连接");
				throw new IOException(part.CloseStatusDescription is { Length: > 0 } reason ? reason : "连接已关闭");
			}
			if (part.MessageType != WebSocketMessageType.Text || message.Length + part.Count > MaxFrameBytes)
				throw new ProtocolException("MaiBot 返回了不支持的桌宠消息");
			message.Write(buffer, 0, part.Count);
		} while (!part.EndOfMessage);

		using var document = JsonDocument.Parse(message.GetBuffer().AsMemory(0, (int)message.Length));
		var root = document.RootElement;
		if (root.ValueKind != JsonValueKind.Object)
			throw new ProtocolException("MaiBot 返回了无效的桌宠消息");
		if (MaiBotHostClient.StringField(root, "type") == "error")
			throw new ProtocolException(MaiBotHostClient.StringField(root, "error"));
		return (root.Clone(), (int)message.Length);
	}

	private static void RequireStage(JsonElement message, string expected)
	{
		if (MaiBotHostClient.StringField(message, "type") != expected || Integer(message, "version") != ProtocolVersion)
			throw new ProtocolException("MaiBot 远端桌宠协议版本不兼容");
	}

	private static int Integer(JsonElement root, string name) =>
		root.TryGetProperty(name, out var value) && value.ValueKind == JsonValueKind.Number &&
		value.TryGetInt32(out var number) ? number : 0;
}
