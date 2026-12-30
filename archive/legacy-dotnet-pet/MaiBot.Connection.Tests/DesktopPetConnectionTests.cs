using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Http;
using System.Net.Sockets;
using System.Net.WebSockets;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using MaiBot.Connection.DesktopPet;
using MaiBot.Connection.Host;
using Xunit;

namespace MaiBot.Connection.Tests;

public sealed class DesktopPetConnectionTests
{
	private const string BotId = "11111111222233334444555555555555";
	private const string ClientId = "aaaaaaaabbbbccccddddeeeeeeeeeeee";
	private static readonly BotInstance TestBot = new(BotId, "Mai", "running");

	[Theory]
	[InlineData("11111111-2222-3333-4444-555555555555", ClientId)]
	[InlineData(BotId, "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")]
	[InlineData("invalid", ClientId)]
	[InlineData(BotId, "invalid")]
	public void Constructor_RejectsNonCompactGuidIds(string botId, string clientId)
	{
		using var host = new MaiBotHostClient("http://127.0.0.1:8001");
		Assert.Throws<ArgumentException>(() =>
			new DesktopPetConnection(host, new BotInstance(botId, "Mai", "running"), clientId));
	}

	[Fact]
	public async Task RunAsync_CompletesHelloReadyHandshakeAndAcksCommands()
	{
		var ackReceived = new TaskCompletionSource<JsonElement>(TaskCreationOptions.RunContinuationsAsynchronously);
		await using var server = new LoopbackWebSocketServer(async (ws, _, token) =>
		{
			await CompleteHandshakeAsync(ws, token);
			await SendJsonAsync(ws, new { type = "show", id = "cmd-42" }, token);
			using var ack = await ReceiveJsonAsync(ws, token);
			if (ack is not null)
				ackReceived.TrySetResult(ack.RootElement.Clone());
			await Task.Delay(Timeout.InfiniteTimeSpan, token);
		});

		using var host = new MaiBotHostClient(server.BaseAddress);
		var connection = new DesktopPetConnection(host, TestBot, ClientId);
		var states = new ConcurrentQueue<PetConnectionState>();
		var ready = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
		using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(10));

		var runTask = connection.RunAsync((state, _) =>
		{
			states.Enqueue(state);
			if (state == PetConnectionState.Ready)
				ready.TrySetResult(true);
		}, (command, _) =>
		{
			Assert.Equal("show", command.GetProperty("type").GetString());
			return Task.FromResult(new DesktopPetCommandResult(new { ok = true }));
		}, cts.Token);

		await ready.Task.WaitAsync(TimeSpan.FromSeconds(5));
		var ackPayload = await ackReceived.Task.WaitAsync(TimeSpan.FromSeconds(5));
		Assert.Equal("ack", ackPayload.GetProperty("type").GetString());
		Assert.Equal("cmd-42", ackPayload.GetProperty("id").GetString());
		Assert.True(ackPayload.GetProperty("result").GetProperty("ok").GetBoolean());

		cts.Cancel();
		await runTask.WaitAsync(TimeSpan.FromSeconds(5));
		Assert.Contains(PetConnectionState.Connecting, states);
		Assert.Contains(PetConnectionState.Ready, states);
	}

	[Fact]
	public async Task RunAsync_TransitionsToLoginRequired_OnCloseStatus4001()
	{
		await using var server = new LoopbackWebSocketServer(async (ws, _, token) =>
		{
			using var hello = await ReceiveJsonAsync(ws, token);
			await ws.CloseOutputAsync((WebSocketCloseStatus)4001, "session expired", token);
		});

		using var host = new MaiBotHostClient(server.BaseAddress);
		var connection = new DesktopPetConnection(host, TestBot, ClientId);
		var finalState = PetConnectionState.Connecting;
		using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(10));

		await connection.RunAsync((state, _) => finalState = state,
			(_, _) => Task.FromResult(new DesktopPetCommandResult()), cts.Token);

		Assert.Equal(PetConnectionState.LoginRequired, finalState);
	}

	[Fact]
	public async Task RunAsync_TransitionsToRejected_OnPolicyViolation()
	{
		await using var server = new LoopbackWebSocketServer(async (ws, _, token) =>
		{
			using var hello = await ReceiveJsonAsync(ws, token);
			await ws.CloseOutputAsync(WebSocketCloseStatus.PolicyViolation, "policy rejected", token);
		});

		using var host = new MaiBotHostClient(server.BaseAddress);
		var connection = new DesktopPetConnection(host, TestBot, ClientId);
		var finalState = PetConnectionState.Connecting;
		var finalDetail = "";
		using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(10));

		await connection.RunAsync((state, detail) =>
		{
			finalState = state;
			finalDetail = detail;
		}, (_, _) => Task.FromResult(new DesktopPetCommandResult()), cts.Token);

		Assert.Equal(PetConnectionState.Rejected, finalState);
		Assert.Equal("policy rejected", finalDetail);
	}

	[Fact]
	public async Task RunAsync_ReconnectsOnHeartbeatTimeout_WhenPongMissing()
	{
		await using var server = new LoopbackWebSocketServer(async (ws, attempt, token) =>
		{
			if (attempt > 1)
			{
				await Task.Delay(Timeout.InfiniteTimeSpan, token);
				return;
			}
			await CompleteHandshakeAsync(ws, token, heartbeatInterval: 1, heartbeatTimeout: 2);
			while (!token.IsCancellationRequested)
			{
				using var msg = await ReceiveJsonAsync(ws, token);
				if (msg is null)
					break;
				// Deliberately ignore ping frames to force heartbeat timeout.
			}
		});

		using var host = new MaiBotHostClient(server.BaseAddress);
		var connection = new DesktopPetConnection(host, TestBot, ClientId);
		var reconnecting = new TaskCompletionSource<string>(TaskCreationOptions.RunContinuationsAsynchronously);
		using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(10));

		var runTask = connection.RunAsync((state, detail) =>
		{
			if (state == PetConnectionState.Reconnecting)
				reconnecting.TrySetResult(detail);
		}, (_, _) => Task.FromResult(new DesktopPetCommandResult()), cts.Token);

		var reason = await reconnecting.Task.WaitAsync(TimeSpan.FromSeconds(8));
		Assert.Contains("心跳超时", reason, StringComparison.Ordinal);

		cts.Cancel();
		await runTask.WaitAsync(TimeSpan.FromSeconds(5));
	}

	[Fact]
	public async Task RunAsync_RejectsFramesExceeding4MiBCap()
	{
		await using var server = new LoopbackWebSocketServer(async (ws, _, token) =>
		{
			await CompleteHandshakeAsync(ws, token);
			var chunk = new byte[64 * 1024];
			Array.Fill(chunk, (byte)'a');
			var remaining = DesktopPetConnection.MaxFrameBytes + 1;
			while (remaining > 0)
			{
				var toSend = Math.Min(chunk.Length, remaining);
				remaining -= toSend;
				await ws.SendAsync(new ArraySegment<byte>(chunk, 0, toSend), WebSocketMessageType.Text,
					endOfMessage: remaining == 0, token);
			}
		});

		using var host = new MaiBotHostClient(server.BaseAddress);
		var connection = new DesktopPetConnection(host, TestBot, ClientId);
		var finalState = PetConnectionState.Connecting;
		using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(10));

		await connection.RunAsync((state, _) => finalState = state,
			(_, _) => Task.FromResult(new DesktopPetCommandResult()), cts.Token);

		Assert.Equal(PetConnectionState.Rejected, finalState);
	}

	[Fact]
	public async Task RunAsync_PreservesEachQueuedCommandAndAckWhileDispatchIsBlocked()
	{
		var ready = new TaskCompletionSource<WebSocket>(TaskCreationOptions.RunContinuationsAsynchronously);
		var firstDispatched = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
		await using var server = new LoopbackWebSocketServer(async (ws, _, token) =>
		{
			await CompleteHandshakeAsync(ws, token);
			ready.SetResult(ws);
			await Task.Delay(Timeout.InfiniteTimeSpan, token);
		});
		using var host = new MaiBotHostClient(server.BaseAddress);
		var connection = new DesktopPetConnection(host, TestBot, ClientId);
		using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(10));
		var runTask = connection.RunAsync((_, _) => { }, async (command, token) =>
		{
			// Wait for both later frames to be in the client queue before reading the first command.
			if (firstDispatched.TrySetResult(true))
			{
				while (connection.PendingCommandCount < 2)
					await Task.Delay(10, token);
			}
			return new DesktopPetCommandResult(new
			{
				id = command.GetProperty("id").GetString(),
				text = command.GetProperty("text").GetString()
			});
		}, cts.Token);

		try
		{
			var ws = await ready.Task.WaitAsync(cts.Token);
			for (var i = 0; i < 3; i++)
			{
				await SendJsonAsync(ws, new { type = "show", id = $"cmd-{i}", text = $"text-{i}" }, cts.Token);
				if (i == 0)
					await firstDispatched.Task.WaitAsync(cts.Token);
			}
			for (var i = 0; i < 3; i++)
			{
				using var ack = await ReceiveJsonAsync(ws, cts.Token);
				Assert.NotNull(ack);
				Assert.Equal("ack", ack.RootElement.GetProperty("type").GetString());
				Assert.Equal($"cmd-{i}", ack.RootElement.GetProperty("id").GetString());
				var result = ack.RootElement.GetProperty("result");
				Assert.Equal($"cmd-{i}", result.GetProperty("id").GetString());
				Assert.Equal($"text-{i}", result.GetProperty("text").GetString());
			}
		}
		finally
		{
			cts.Cancel();
			await runTask.WaitAsync(TimeSpan.FromSeconds(5));
		}
	}

	[Fact]
	public async Task RunAsync_EnforcesInboundBoundedChannel8Backpressure()
	{
		var firstDispatched = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
		await using var server = new LoopbackWebSocketServer(async (ws, attempt, token) =>
		{
			if (attempt > 1)
			{
				await Task.Delay(Timeout.InfiniteTimeSpan, token);
				return;
			}
			await CompleteHandshakeAsync(ws, token);
			await SendJsonAsync(ws, new { type = "show", id = "cmd-0" }, token);
			await firstDispatched.Task.WaitAsync(TimeSpan.FromSeconds(5), token);
			// 8 commands fill BoundedChannel(8); the 9th triggers backpressure overflow.
			for (var i = 1; i <= DesktopPetConnection.InboundChannelCapacity + 1; i++)
				await SendJsonAsync(ws, new { type = "show", id = $"cmd-{i}" }, token);
			await Task.Delay(Timeout.InfiniteTimeSpan, token);
		});

		using var host = new MaiBotHostClient(server.BaseAddress);
		var connection = new DesktopPetConnection(host, TestBot, ClientId);
		var reconnecting = new TaskCompletionSource<string>(TaskCreationOptions.RunContinuationsAsynchronously);
		using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(10));

		var runTask = connection.RunAsync((state, detail) =>
		{
			if (state == PetConnectionState.Reconnecting)
				reconnecting.TrySetResult(detail);
		}, async (_, token) =>
		{
			firstDispatched.TrySetResult(true);
			await Task.Delay(Timeout.InfiniteTimeSpan, token);
			return new DesktopPetCommandResult();
		}, cts.Token);

		var reason = await reconnecting.Task.WaitAsync(TimeSpan.FromSeconds(5));
		Assert.Contains("积压过多", reason, StringComparison.Ordinal);

		cts.Cancel();
		await runTask.WaitAsync(TimeSpan.FromSeconds(5));
	}

	[Fact]
	public async Task OutboundCallerCancellation_DoesNotAbortLiveSharedWebSocket()
	{
		var ackAfterCancel = new TaskCompletionSource<string>(TaskCreationOptions.RunContinuationsAsynchronously);
		var sendAfterCancel = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
		await using var server = new LoopbackWebSocketServer(async (ws, _, token) =>
		{
			await CompleteHandshakeAsync(ws, token);
			await sendAfterCancel.Task.WaitAsync(TimeSpan.FromSeconds(5), token);
			await SendJsonAsync(ws, new { type = "show", id = "cmd-still-alive" }, token);
			while (!token.IsCancellationRequested)
			{
				using var msg = await ReceiveJsonAsync(ws, token);
				if (msg is null)
					break;
				if (msg.RootElement.GetProperty("type").GetString() == "ack")
				{
					ackAfterCancel.TrySetResult(msg.RootElement.GetProperty("id").GetString() ?? "");
					break;
				}
			}
			await Task.Delay(Timeout.InfiniteTimeSpan, token);
		});

		using var host = new MaiBotHostClient(server.BaseAddress);
		var connection = new DesktopPetConnection(host, TestBot, ClientId);
		var ready = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
		using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(10));

		var runTask = connection.RunAsync((state, _) =>
		{
			if (state == PetConnectionState.Ready)
				ready.TrySetResult(true);
		}, (_, _) => Task.FromResult(new DesktopPetCommandResult(new { ok = true })), cts.Token);

		await ready.Task.WaitAsync(TimeSpan.FromSeconds(5));
		using var callerCts = new CancellationTokenSource();
		callerCts.Cancel();
		await Assert.ThrowsAnyAsync<OperationCanceledException>(() => connection.NotifyClickAsync(callerCts.Token));

		sendAfterCancel.TrySetResult(true);
		var ackId = await ackAfterCancel.Task.WaitAsync(TimeSpan.FromSeconds(5));
		Assert.Equal("cmd-still-alive", ackId);

		cts.Cancel();
		await runTask.WaitAsync(TimeSpan.FromSeconds(5));
	}

	[Fact]
	public async Task SendChatAsync_ValidatesRequestIdEchoAndCountsRunesForEmoji()
	{
		var echoMismatch = false;
		string? seenConnectionHeader = null;
		using var httpHandler = new StubHttpMessageHandler(request =>
		{
			seenConnectionHeader = request.Headers.TryGetValues("X-Desktop-Pet-Connection", out var values)
				? values.FirstOrDefault()
				: null;
			var path = request.RequestUri!.AbsolutePath;
			var requestId = path[(path.LastIndexOf('/') + 1)..];
			var echoed = echoMismatch ? "mismatched-request-id" : requestId;
			var body = $$"""{"accepted":true,"request_id":"{{echoed}}","message_id":"msg-99"}""";
			return new HttpResponseMessage(HttpStatusCode.OK)
			{
				Content = new StringContent(body, Encoding.UTF8, "application/json")
			};
		});

		await using var server = new LoopbackWebSocketServer(async (ws, _, token) =>
		{
			await CompleteHandshakeAsync(ws, token, connectionId: "conn-xyz");
			await Task.Delay(Timeout.InfiniteTimeSpan, token);
		});

		using var host = new MaiBotHostClient(server.BaseAddress, httpHandler);
		var connection = new DesktopPetConnection(host, TestBot, ClientId);
		var ready = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
		using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(10));

		var runTask = connection.RunAsync((state, _) =>
		{
			if (state == PetConnectionState.Ready)
				ready.TrySetResult(true);
		}, (_, _) => Task.FromResult(new DesktopPetCommandResult()), cts.Token);

		await ready.Task.WaitAsync(TimeSpan.FromSeconds(5));

		// 5,001 emoji == 10,002 UTF-16 chars, but only 5,001 Unicode scalar values (runes <= 10,000).
		var emojiMessage = string.Concat(Enumerable.Repeat("😀", 5001));
		Assert.Equal(10_002, emojiMessage.Length);
		var receipt = await connection.SendChatAsync(emojiMessage, cts.Token);
		Assert.Equal("msg-99", receipt.MessageId);
		Assert.Equal("conn-xyz", seenConnectionHeader);

		// 10,001 emoji exceeds 10,000 runes -> rejected cleanly.
		var tooManyEmoji = string.Concat(Enumerable.Repeat("😀", DesktopPetConnection.MaxChatRunes + 1));
		await Assert.ThrowsAsync<ArgumentException>(() => connection.SendChatAsync(tooManyEmoji, cts.Token));

		// Mismatched request_id echo -> rejected cleanly.
		echoMismatch = true;
		await Assert.ThrowsAsync<InvalidDataException>(() => connection.SendChatAsync("hello", cts.Token));

		cts.Cancel();
		await runTask.WaitAsync(TimeSpan.FromSeconds(5));
	}

	[Fact]
	public void SerializeAck_EncodesScreenCaptureAndBase64Utf8Identically()
	{
		var png = new byte[] { 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0xFB, 0xFF, 0x3E, 0x3F };
		var capturedAt = new DateTimeOffset(2026, 12, 24, 9, 30, 0, TimeSpan.Zero);
		var base64Utf8 = Encoding.ASCII.GetBytes(Convert.ToBase64String(png));

		var frameFromPng = DesktopPetConnection.SerializeAck("cmd-1",
			DesktopPetCommandResult.ScreenCapture(png, capturedAt));
		var frameFromUtf8 = DesktopPetConnection.SerializeAck("cmd-1",
			DesktopPetCommandResult.ScreenCaptureBase64Utf8(base64Utf8, capturedAt));

		using var doc1 = JsonDocument.Parse(frameFromPng);
		using var doc2 = JsonDocument.Parse(frameFromUtf8);
		Assert.Equal("ack", doc1.RootElement.GetProperty("type").GetString());
		Assert.Equal("cmd-1", doc1.RootElement.GetProperty("id").GetString());
		var b1 = doc1.RootElement.GetProperty("result").GetProperty("base64").GetString();
		var b2 = doc2.RootElement.GetProperty("result").GetProperty("base64").GetString();
		Assert.Equal(b1, b2);
		Assert.Equal(png, Convert.FromBase64String(b1!));
	}

	private static async Task CompleteHandshakeAsync(WebSocket ws, CancellationToken token,
		string connectionId = "conn-123", int heartbeatInterval = 30, int heartbeatTimeout = 60)
	{
		using var clientHello = await ReceiveJsonAsync(ws, token);
		Assert.NotNull(clientHello);
		Assert.Equal("hello", clientHello.RootElement.GetProperty("type").GetString());

		await SendJsonAsync(ws, new
		{
			type = "hello",
			version = 1,
			connection_id = connectionId,
			heartbeat_interval = heartbeatInterval,
			heartbeat_timeout = heartbeatTimeout
		}, token);

		using var clientReady = await ReceiveJsonAsync(ws, token);
		Assert.NotNull(clientReady);
		Assert.Equal("ready", clientReady.RootElement.GetProperty("type").GetString());

		await SendJsonAsync(ws, new { type = "ready", version = 1 }, token);
	}

	private static Task SendJsonAsync(WebSocket ws, object payload, CancellationToken token)
	{
		var bytes = JsonSerializer.SerializeToUtf8Bytes(payload);
		return ws.SendAsync(new ArraySegment<byte>(bytes), WebSocketMessageType.Text, true, token);
	}

	private static async Task<JsonDocument?> ReceiveJsonAsync(WebSocket ws, CancellationToken token)
	{
		using var ms = new MemoryStream();
		var buffer = new byte[4096];
		while (true)
		{
			var result = await ws.ReceiveAsync(new ArraySegment<byte>(buffer), token);
			if (result.MessageType == WebSocketMessageType.Close)
				return null;
			ms.Write(buffer, 0, result.Count);
			if (result.EndOfMessage)
				break;
		}
		return JsonDocument.Parse(ms.GetBuffer().AsMemory(0, (int)ms.Length));
	}

	private sealed class StubHttpMessageHandler(Func<HttpRequestMessage, HttpResponseMessage> respond)
		: HttpMessageHandler
	{
		protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request,
			CancellationToken cancellationToken) =>
			Task.FromResult(respond(request));
	}

	private sealed class LoopbackWebSocketServer : IAsyncDisposable
	{
		private readonly TcpListener _listener;
		private readonly CancellationTokenSource _cts = new();
		private readonly Func<WebSocket, int, CancellationToken, Task> _onConnection;
		private readonly Task _acceptLoop;
		private int _connectionCount;

		public int Port { get; }
		public string BaseAddress => $"http://127.0.0.1:{Port}";

		public LoopbackWebSocketServer(Func<WebSocket, int, CancellationToken, Task> onConnection)
		{
			_onConnection = onConnection;
			_listener = new TcpListener(IPAddress.Loopback, 0);
			_listener.Start();
			Port = ((IPEndPoint)_listener.LocalEndpoint).Port;
			_acceptLoop = AcceptLoopAsync();
		}

		private async Task AcceptLoopAsync()
		{
			var token = _cts.Token;
			var active = new List<Task>();
			try
			{
				while (!token.IsCancellationRequested)
				{
					TcpClient client;
					try
					{
						client = await _listener.AcceptTcpClientAsync(token).ConfigureAwait(false);
					}
					catch (OperationCanceledException)
					{
						break;
					}
					catch (SocketException) when (token.IsCancellationRequested)
					{
						break;
					}
					catch (ObjectDisposedException)
					{
						break;
					}

					var attempt = Interlocked.Increment(ref _connectionCount);
					active.Add(HandleClientAsync(client, attempt, token));
				}
			}
			finally
			{
				await Task.WhenAll(active).ConfigureAwait(ConfigureAwaitOptions.SuppressThrowing);
			}
		}

		private async Task HandleClientAsync(TcpClient client, int attempt, CancellationToken token)
		{
			using (client)
			{
				using var stream = client.GetStream();
				var headers = await ReadHttpHeadersAsync(stream, token).ConfigureAwait(false);
				if (headers is null)
					return;

				var key = ExtractHeader(headers, "Sec-WebSocket-Key");
				if (string.IsNullOrEmpty(key))
					return;

				var accept = Convert.ToBase64String(
					SHA1.HashData(Encoding.ASCII.GetBytes(key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11")));
				var response =
					"HTTP/1.1 101 Switching Protocols\r\n" +
					"Connection: Upgrade\r\n" +
					"Upgrade: websocket\r\n" +
					$"Sec-WebSocket-Accept: {accept}\r\n\r\n";
				var responseBytes = Encoding.ASCII.GetBytes(response);
				await stream.WriteAsync(responseBytes.AsMemory(), token).ConfigureAwait(false);
				await stream.FlushAsync(token).ConfigureAwait(false);

				using var socket = WebSocket.CreateFromStream(
					stream, isServer: true, subProtocol: null, keepAliveInterval: Timeout.InfiniteTimeSpan);
				try
				{
					await _onConnection(socket, attempt, token).ConfigureAwait(false);
				}
				catch (OperationCanceledException) when (token.IsCancellationRequested)
				{
				}
				catch (WebSocketException)
				{
				}
				catch (IOException)
				{
				}
			}
		}

		private static async Task<string?> ReadHttpHeadersAsync(NetworkStream stream, CancellationToken token)
		{
			var buffer = new byte[16 * 1024];
			var total = 0;
			while (total < buffer.Length)
			{
				var read = await stream.ReadAsync(buffer.AsMemory(total, buffer.Length - total), token)
					.ConfigureAwait(false);
				if (read == 0)
					return null;
				total += read;
				if (total >= 4)
				{
					var text = Encoding.ASCII.GetString(buffer, 0, total);
					var end = text.IndexOf("\r\n\r\n", StringComparison.Ordinal);
					if (end >= 0)
						return text[..end];
				}
			}
			return null;
		}

		private static string? ExtractHeader(string headers, string name)
		{
			foreach (var line in headers.Split("\r\n", StringSplitOptions.RemoveEmptyEntries))
			{
				var colon = line.IndexOf(':');
				if (colon <= 0)
					continue;
				if (string.Equals(line[..colon].Trim(), name, StringComparison.OrdinalIgnoreCase))
					return line[(colon + 1)..].Trim();
			}
			return null;
		}

		public async ValueTask DisposeAsync()
		{
			_cts.Cancel();
			_listener.Stop();
			await _acceptLoop.ConfigureAwait(ConfigureAwaitOptions.SuppressThrowing);
			_cts.Dispose();
		}
	}
}
