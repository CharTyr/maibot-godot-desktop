using System;
using System.Runtime.Versioning;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using MaiBot.Connection.Host;

namespace MaiBot.Godot.Desktop;

internal static class WindowsSessionCache
{
	[SupportedOSPlatform("windows")]
	public static string Protect(WebUiSessionCookie session, Uri address)
	{
		var bytes = JsonSerializer.SerializeToUtf8Bytes(session);
		try
		{
			return Convert.ToBase64String(ProtectedData.Protect(bytes, AddressEntropy(address),
				DataProtectionScope.CurrentUser));
		}
		finally
		{
			CryptographicOperations.ZeroMemory(bytes);
		}
	}

	[SupportedOSPlatform("windows")]
	public static WebUiSessionCookie? Unprotect(string encrypted, Uri address)
	{
		try
		{
			var bytes = ProtectedData.Unprotect(Convert.FromBase64String(encrypted), AddressEntropy(address),
				DataProtectionScope.CurrentUser);
			try
			{
				return JsonSerializer.Deserialize<WebUiSessionCookie>(bytes);
			}
			finally
			{
				CryptographicOperations.ZeroMemory(bytes);
			}
		}
		catch (Exception exception) when (exception is FormatException or CryptographicException or JsonException)
		{
			return null;
		}
	}

	internal static byte[] AddressEntropy(Uri address) => Encoding.UTF8.GetBytes(address.AbsoluteUri);
}
