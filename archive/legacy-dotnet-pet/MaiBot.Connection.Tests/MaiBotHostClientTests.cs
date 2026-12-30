using System;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using MaiBot.Connection.Host;
using Xunit;

namespace MaiBot.Connection.Tests;

public sealed class MaiBotHostClientTests
{
	[Theory]
	[InlineData("http://127.0.0.1:8001")]
	[InlineData("http://localhost:8001")]
	[InlineData("http://LOCALHOST:8001")]
	[InlineData("http://[::1]:8001")]
	[InlineData("https://example.com")]
	[InlineData("https://192.168.1.50:8443")]
	public void Constructor_AllowsLoopbackHttpAndRemoteHttps(string address)
	{
		using var client = new MaiBotHostClient(address);
		Assert.EndsWith("/", client.Address.AbsoluteUri, StringComparison.Ordinal);
	}

	[Theory]
	[InlineData("http://example.com")]
	[InlineData("http://example.com:8001")]
	[InlineData("http://192.168.1.50:8001")]
	[InlineData("http://10.0.0.5:8001")]
	[InlineData("http://localhost.evil.com:8001")]
	[InlineData("ftp://127.0.0.1:8001")]
	[InlineData("http://user:pass@127.0.0.1:8001")]
	[InlineData("http://127.0.0.1:8001/?a=1")]
	[InlineData("http://127.0.0.1:8001/#frag")]
	[InlineData("")]
	[InlineData("not-a-uri")]
	public void Constructor_RejectsNonLoopbackHttpAndMalformedAddresses(string address)
	{
		Assert.Throws<ArgumentException>(() => new MaiBotHostClient(address));
	}

	[Fact]
	public void TryRestoreSessionCookie_RejectsSecureCookieOnHttp()
	{
		using var client = new MaiBotHostClient("http://127.0.0.1:8001");
		var secureCookie = new WebUiSessionCookie(
			"maibot_host_session_main",
			"secret-token",
			DateTimeOffset.UtcNow.AddHours(1),
			Secure: true);

		Assert.False(client.TryRestoreSessionCookie(secureCookie));
		Assert.Null(client.GetSessionCookie());
	}

	[Fact]
	public void TryRestoreSessionCookie_AcceptsSecureCookieOnHttpsAndRoundTrips()
	{
		using var client = new MaiBotHostClient("https://example.com:8443");
		var expires = DateTimeOffset.UtcNow.AddHours(2);
		var secureCookie = new WebUiSessionCookie(
			"maibot_host_session_main",
			"secret-token",
			expires,
			Secure: true);

		Assert.True(client.TryRestoreSessionCookie(secureCookie));
		var restored = client.GetSessionCookie();
		Assert.NotNull(restored);
		Assert.Equal("maibot_host_session_main", restored.Name);
		Assert.Equal("secret-token", restored.Value);
		Assert.True(restored.Secure);
		Assert.True(Math.Abs((restored.ExpiresAt - expires).TotalSeconds) < 2);
	}

	[Fact]
	public void TryRestoreSessionCookie_RejectsExpiredOrInvalidPrefixCookies()
	{
		using var client = new MaiBotHostClient("https://example.com");

		var expiredNow = new WebUiSessionCookie(
			"maibot_host_session_main",
			"secret-token",
			DateTimeOffset.UtcNow.AddMilliseconds(-1),
			Secure: true);
		var wrongPrefix = new WebUiSessionCookie(
			"other_session",
			"secret-token",
			DateTimeOffset.UtcNow.AddHours(1),
			Secure: true);
		var emptyValue = new WebUiSessionCookie(
			"maibot_host_session_main",
			"",
			DateTimeOffset.UtcNow.AddHours(1),
			Secure: true);

		Assert.False(client.TryRestoreSessionCookie(expiredNow));
		Assert.False(client.TryRestoreSessionCookie(wrongPrefix));
		Assert.False(client.TryRestoreSessionCookie(emptyValue));
		Assert.Null(client.GetSessionCookie());
	}

	[Fact]
	public void GetSocketAddress_MapsHttpToWsAndHttpsToWss()
	{
		using var httpClient = new MaiBotHostClient("http://127.0.0.1:8001");
		using var httpsClient = new MaiBotHostClient("https://example.com");

		Assert.Equal("ws://127.0.0.1:8001/api/test/ws", httpClient.GetSocketAddress("api/test/ws").AbsoluteUri);
		Assert.Equal("wss://example.com/api/test/ws", httpsClient.GetSocketAddress("api/test/ws").AbsoluteUri);
	}

	[Fact]
	public async Task LoginAsync_ThrowsInvalidDataException_WhenBotsFieldMissingInEmptyObject()
	{
		using var handler = new StubHttpMessageHandler(request => request.RequestUri!.AbsolutePath switch
		{
			"/api/webui/auth/check" => JsonResponse(HttpStatusCode.OK, """{"authenticated":true}"""),
			"/api/host/bots" => JsonResponse(HttpStatusCode.OK, "{}"),
			_ => JsonResponse(HttpStatusCode.NotFound, "{}")
		});
		using var client = new MaiBotHostClient("http://127.0.0.1:8001", handler);

		await Assert.ThrowsAsync<InvalidDataException>(() => client.LoginAsync("", CancellationToken.None));
	}

	[Fact]
	public async Task LoginAsync_ValidatesBotGuidAndReturnsInstances()
	{
		const string validId = "0123456789abcdef0123456789abcdef";
		using var validHandler = new StubHttpMessageHandler(request => request.RequestUri!.AbsolutePath switch
		{
			"/api/webui/auth/check" => JsonResponse(HttpStatusCode.OK, """{"authenticated":true}"""),
			"/api/host/bots" => JsonResponse(HttpStatusCode.OK,
				$$"""{"bots":[{"bot_id":"{{validId}}","name":"Mai","status":"running"}]}"""),
			_ => JsonResponse(HttpStatusCode.NotFound, "{}")
		});
		using var validClient = new MaiBotHostClient("http://127.0.0.1:8001", validHandler);

		var bots = await validClient.LoginAsync("", CancellationToken.None);
		var bot = Assert.Single(bots);
		Assert.Equal(validId, bot.Id);
		Assert.Equal("Mai", bot.Name);
		Assert.Equal("running", bot.Status);

		using var badGuidHandler = new StubHttpMessageHandler(request => request.RequestUri!.AbsolutePath switch
		{
			"/api/webui/auth/check" => JsonResponse(HttpStatusCode.OK, """{"authenticated":true}"""),
			"/api/host/bots" => JsonResponse(HttpStatusCode.OK,
				"""{"bots":[{"bot_id":"not-a-valid-guid","name":"Bad","status":"running"}]}"""),
			_ => JsonResponse(HttpStatusCode.NotFound, "{}")
		});
		using var badClient = new MaiBotHostClient("http://127.0.0.1:8001", badGuidHandler);

		await Assert.ThrowsAsync<InvalidDataException>(() => badClient.LoginAsync("", CancellationToken.None));
	}

	[Fact]
	public async Task RequestAsync_Handles401AndEmptyOrMalformedJsonErrorBodiesWithoutJsonException()
	{
		using var unauthorizedHandler = new StubHttpMessageHandler(_ =>
			JsonResponse(HttpStatusCode.Unauthorized, """{"detail":"expired"}"""));
		using var unauthorizedClient = new MaiBotHostClient("http://127.0.0.1:8001", unauthorizedHandler);
		await Assert.ThrowsAsync<UnauthorizedAccessException>(() =>
			unauthorizedClient.RequestAsync(HttpMethod.Get, "api/webui/auth/check", null, null, CancellationToken.None));

		using var detailHandler = new StubHttpMessageHandler(_ =>
			JsonResponse(HttpStatusCode.BadRequest, """{"detail":"自定义错误"}"""));
		using var detailClient = new MaiBotHostClient("http://127.0.0.1:8001", detailHandler);
		var detailError = await Assert.ThrowsAsync<HttpRequestException>(() =>
			detailClient.RequestAsync(HttpMethod.Get, "api/webui/auth/check", null, null, CancellationToken.None));
		Assert.Equal("自定义错误", detailError.Message);
		Assert.Equal(HttpStatusCode.BadRequest, detailError.StatusCode);

		using var emptyErrorHandler = new StubHttpMessageHandler(_ =>
			JsonResponse(HttpStatusCode.InternalServerError, ""));
		using var emptyErrorClient = new MaiBotHostClient("http://127.0.0.1:8001", emptyErrorHandler);
		var emptyError = await Assert.ThrowsAsync<HttpRequestException>(() =>
			emptyErrorClient.RequestAsync(HttpMethod.Get, "api/webui/auth/check", null, null, CancellationToken.None));
		Assert.Equal(HttpStatusCode.InternalServerError, emptyError.StatusCode);

		using var malformedErrorHandler = new StubHttpMessageHandler(_ =>
			JsonResponse(HttpStatusCode.BadGateway, "{broken-json"));
		using var malformedErrorClient = new MaiBotHostClient("http://127.0.0.1:8001", malformedErrorHandler);
		var malformedError = await Assert.ThrowsAsync<HttpRequestException>(() =>
			malformedErrorClient.RequestAsync(HttpMethod.Get, "api/webui/auth/check", null, null, CancellationToken.None));
		Assert.Equal(HttpStatusCode.BadGateway, malformedError.StatusCode);
	}

	[Fact]
	public async Task RequestAsync_Enforces4MiBResponseCap_WithAndWithoutContentLength()
	{
		var oversized = new byte[MaiBotHostClient.MaxResponseBytes + 1];
		Array.Fill(oversized, (byte)'a');

		using var fixedLengthHandler = new StubHttpMessageHandler(_ => new HttpResponseMessage(HttpStatusCode.OK)
		{
			Content = new ByteArrayContent(oversized)
		});
		using var fixedClient = new MaiBotHostClient("http://127.0.0.1:8001", fixedLengthHandler);
		await Assert.ThrowsAsync<InvalidDataException>(() =>
			fixedClient.RequestAsync(HttpMethod.Get, "api/test", null, null, CancellationToken.None));

		using var streamingHandler = new StubHttpMessageHandler(_ => new HttpResponseMessage(HttpStatusCode.OK)
		{
			Content = new StreamContent(new UnseekableZeroStream(MaiBotHostClient.MaxResponseBytes + 1))
		});
		using var streamingClient = new MaiBotHostClient("http://127.0.0.1:8001", streamingHandler);
		await Assert.ThrowsAsync<InvalidDataException>(() =>
			streamingClient.RequestAsync(HttpMethod.Get, "api/test", null, null, CancellationToken.None));
	}

	[Theory]
	[InlineData("")]
	[InlineData("has space")]
	[InlineData("bad\r\nX-Injected: 1")]
	[InlineData("中文id")]
	public async Task RequestAsync_RejectsInvalidConnectionIdHeader(string invalidConnectionId)
	{
		using var handler = new StubHttpMessageHandler(_ => JsonResponse(HttpStatusCode.OK, "{}"));
		using var client = new MaiBotHostClient("http://127.0.0.1:8001", handler);

		await Assert.ThrowsAsync<ArgumentException>(() =>
			client.RequestAsync(HttpMethod.Get, "api/test", null, invalidConnectionId, CancellationToken.None));
	}

	private static HttpResponseMessage JsonResponse(HttpStatusCode statusCode, string body) =>
		new(statusCode)
		{
			Content = new StringContent(body, Encoding.UTF8, "application/json")
		};

	private sealed class StubHttpMessageHandler(Func<HttpRequestMessage, HttpResponseMessage> respond)
		: HttpMessageHandler
	{
		protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request,
			CancellationToken cancellationToken) =>
			Task.FromResult(respond(request));
	}

	private sealed class UnseekableZeroStream(int totalBytes) : Stream
	{
		private int _remaining = totalBytes;

		public override bool CanRead => true;
		public override bool CanSeek => false;
		public override bool CanWrite => false;
		public override long Length => throw new NotSupportedException();
		public override long Position
		{
			get => throw new NotSupportedException();
			set => throw new NotSupportedException();
		}

		public override int Read(byte[] buffer, int offset, int count)
		{
			var take = Math.Min(count, _remaining);
			if (take <= 0)
				return 0;
			Array.Fill(buffer, (byte)'x', offset, take);
			_remaining -= take;
			return take;
		}

		public override ValueTask<int> ReadAsync(Memory<byte> buffer, CancellationToken cancellationToken = default)
		{
			var take = Math.Min(buffer.Length, _remaining);
			if (take <= 0)
				return ValueTask.FromResult(0);
			buffer.Span[..take].Fill((byte)'x');
			_remaining -= take;
			return ValueTask.FromResult(take);
		}

		public override void Flush()
		{
		}

		public override long Seek(long offset, SeekOrigin origin) => throw new NotSupportedException();
		public override void SetLength(long value) => throw new NotSupportedException();
		public override void Write(byte[] buffer, int offset, int count) => throw new NotSupportedException();
	}
}
