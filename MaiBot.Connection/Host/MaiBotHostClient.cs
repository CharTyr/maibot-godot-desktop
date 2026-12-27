using System;
using System.Collections.Generic;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Net.Http.Json;
using System.Net.WebSockets;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;

namespace MaiBot.Connection.Host;

public sealed record BotInstance(string Id, string Name, string Status);
public sealed record WebUiSessionCookie(string Name, string Value, DateTimeOffset ExpiresAt, bool Secure);

public sealed class MaiBotHostClient : IDisposable
{
	private const string AuthCheckPath = "api/webui/auth/check";
	private const string SessionCookiePrefix = "maibot_host_session_";
	private readonly HttpClient _http;
	private readonly CookieContainer _cookies = new();

	public Uri Address { get; }

	public MaiBotHostClient(string address)
	{
		if (!Uri.TryCreate(address.Trim(), UriKind.Absolute, out var uri) ||
			uri.Scheme is not ("http" or "https") || uri.Host.Length == 0 ||
			uri.UserInfo.Length != 0 || uri.Query.Length != 0 || uri.Fragment.Length != 0)
			throw new ArgumentException("请输入有效的 WebUI 地址，例如 http://127.0.0.1:8001");

		Address = new Uri(uri.AbsoluteUri.TrimEnd('/') + "/");
		_http = new HttpClient(new HttpClientHandler { CookieContainer = _cookies, AllowAutoRedirect = false })
		{
			BaseAddress = Address,
			Timeout = TimeSpan.FromSeconds(20)
		};
	}

	public WebUiSessionCookie? GetSessionCookie()
	{
		foreach (Cookie cookie in _cookies.GetCookies(new Uri(Address, AuthCheckPath)))
		{
			if (cookie.Name.StartsWith(SessionCookiePrefix, StringComparison.Ordinal) &&
				cookie.Path == "/" && cookie.Expires != DateTime.MinValue)
				return new WebUiSessionCookie(cookie.Name, cookie.Value, cookie.Expires.ToUniversalTime(), cookie.Secure);
		}

		return null;
	}

	public bool TryRestoreSessionCookie(WebUiSessionCookie session)
	{
		if (session.Name?.StartsWith(SessionCookiePrefix, StringComparison.Ordinal) != true ||
			string.IsNullOrEmpty(session.Value) || session.ExpiresAt <= DateTimeOffset.UtcNow ||
			(session.Secure && Address.Scheme != Uri.UriSchemeHttps))
			return false;

		try
		{
			_cookies.Add(Address, new Cookie(session.Name, session.Value, "/")
			{
				HttpOnly = true,
				Secure = session.Secure,
				Expires = session.ExpiresAt.UtcDateTime
			});
			return true;
		}
		catch (CookieException)
		{
			return false;
		}
	}

	public async Task<IReadOnlyList<BotInstance>> LoginAsync(string password, CancellationToken cancellationToken)
	{
		var check = await RequestAsync(HttpMethod.Get, AuthCheckPath, null, null, cancellationToken)
			.ConfigureAwait(false);
		if (!IsTrue(check, "authenticated"))
		{
			if (string.IsNullOrWhiteSpace(password))
				throw new UnauthorizedAccessException("请输入 MaiBot WebUI 密码");
			check = await RequestAsync(HttpMethod.Post, "api/webui/auth/verify",
				new { token = password }, null, cancellationToken).ConfigureAwait(false);
			if (!IsTrue(check, "valid"))
				throw new UnauthorizedAccessException("WebUI 密码无效");
		}
		if (IsTrue(check, "requires_custom_token"))
			throw new UnauthorizedAccessException("请先在 MaiBot WebUI 完成首次设置");

		var result = await RequestAsync(HttpMethod.Get, "api/host/bots", null, null, cancellationToken)
			.ConfigureAwait(false);
		if (!result.TryGetProperty("bots", out var rows) || rows.ValueKind != JsonValueKind.Array)
			throw new InvalidDataException("宿主返回了无效的 Bot 列表");
		var bots = new List<BotInstance>();
		foreach (var row in rows.EnumerateArray())
		{
			var id = StringField(row, "bot_id");
			if (!Guid.TryParseExact(id, "N", out _))
				throw new InvalidDataException("宿主返回了无效的 Bot ID");
			bots.Add(new BotInstance(id, StringField(row, "name"), StringField(row, "status")));
		}
		return bots;
	}

	internal ClientWebSocket CreateSocket() => new() { Options = { Cookies = _cookies } };

	internal Uri GetSocketAddress(string path) => new UriBuilder(new Uri(Address, path))
	{
		Scheme = Address.Scheme == "https" ? "wss" : "ws",
		Port = Address.IsDefaultPort ? -1 : Address.Port
	}.Uri;

	internal async Task<JsonElement> RequestAsync(HttpMethod method, string path, object? payload,
		string? connectionId, CancellationToken cancellationToken)
	{
		using var request = new HttpRequestMessage(method, path);
		if (payload is not null)
			request.Content = JsonContent.Create(payload);
		if (connectionId is not null)
			request.Headers.Add("X-Desktop-Pet-Connection", connectionId);
		using var response = await _http.SendAsync(request, cancellationToken).ConfigureAwait(false);
		if (response.StatusCode == HttpStatusCode.Unauthorized)
			throw new UnauthorizedAccessException("WebUI 会话已过期，请重新登录");
		if (!response.IsSuccessStatusCode)
		{
			var detail = $"MaiBot 返回 HTTP {(int)response.StatusCode}";
			if (response.Content.Headers.ContentType?.MediaType == "application/json")
			{
				using var error = await JsonDocument.ParseAsync(
					await response.Content.ReadAsStreamAsync(cancellationToken).ConfigureAwait(false),
					cancellationToken: cancellationToken).ConfigureAwait(false);
				var message = StringField(error.RootElement, "detail");
				if (message.Length > 0)
					detail = message;
			}
			throw new HttpRequestException(detail, null, response.StatusCode);
		}

		using var data = await JsonDocument.ParseAsync(
			await response.Content.ReadAsStreamAsync(cancellationToken).ConfigureAwait(false),
			cancellationToken: cancellationToken).ConfigureAwait(false);
		if (data.RootElement.ValueKind != JsonValueKind.Object)
			throw new InvalidDataException("MaiBot 返回了无效的响应");
		return data.RootElement.Clone();
	}

	internal static string StringField(JsonElement element, string name) =>
		element.ValueKind == JsonValueKind.Object && element.TryGetProperty(name, out var value) &&
		value.ValueKind == JsonValueKind.String ? value.GetString() ?? "" : "";

	internal static bool IsTrue(JsonElement element, string name) =>
		element.TryGetProperty(name, out var value) && value.ValueKind == JsonValueKind.True;

	public void Dispose() => _http.Dispose();
}
