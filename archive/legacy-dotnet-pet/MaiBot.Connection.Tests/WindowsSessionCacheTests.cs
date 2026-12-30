using System;
using System.Collections.Generic;
using System.Threading;
using MaiBot.Connection.Host;
using MaiBot.Godot.Desktop;
using Xunit;

namespace MaiBot.Connection.Tests;

public sealed class WindowsSessionCacheTests
{
	[Fact]
	public void AddressEntropy_DiffersAcrossOriginsAndPorts()
	{
		var e1 = WindowsSessionCache.AddressEntropy(new Uri("http://127.0.0.1:8001/"));
		var e2 = WindowsSessionCache.AddressEntropy(new Uri("http://127.0.0.1:8002/"));
		var e3 = WindowsSessionCache.AddressEntropy(new Uri("https://example.com/"));

		Assert.NotEmpty(e1);
		Assert.NotEqual(e1, e2);
		Assert.NotEqual(e1, e3);
	}

	[Fact]
	public void ProtectAndUnprotect_RoundTripsOnWindowsAndRejectsWrongEntropyOrCorruptInput()
	{
		if (!OperatingSystem.IsWindows())
			return;

		var address = new Uri("https://example.com:8443/");
		var otherAddress = new Uri("https://other.example.com:8443/");
		var cookie = new WebUiSessionCookie(
			"maibot_host_session_main",
			"opaque-session-token",
			DateTimeOffset.UtcNow.AddHours(6),
			Secure: true);

		var protectedBlob = WindowsSessionCache.Protect(cookie, address);
		Assert.False(string.IsNullOrWhiteSpace(protectedBlob));

		var restored = WindowsSessionCache.Unprotect(protectedBlob, address);
		Assert.NotNull(restored);
		Assert.Equal(cookie.Name, restored.Name);
		Assert.Equal(cookie.Value, restored.Value);
		Assert.Equal(cookie.Secure, restored.Secure);
		Assert.Equal(cookie.ExpiresAt, restored.ExpiresAt);

		Assert.Null(WindowsSessionCache.Unprotect(protectedBlob, otherAddress));
		Assert.Null(WindowsSessionCache.Unprotect("not-valid-base64!!!", address));
		Assert.Null(WindowsSessionCache.Unprotect(Convert.ToBase64String(new byte[] { 1, 2, 3, 4 }), address));
	}

	[Fact]
	public void RunningApplications_BuildApplications_JoinsWindowTitlesAndCapsAt10000()
	{
		var processes = new List<(int Pid, string Name)>(RunningApplications.MaxApplications + 50);
		for (var i = 1; i <= RunningApplications.MaxApplications + 50; i++)
			processes.Add((i, i == 1 ? new string('p', RunningApplications.MaxFieldLength + 100) : $"proc-{i}"));

		var titles = new Dictionary<int, string>
		{
			[1] = new string('t', RunningApplications.MaxFieldLength + 50),
			[2] = "Main Editor Window"
		};

		var result = RunningApplications.BuildApplications(processes, titles, CancellationToken.None);

		Assert.Equal(RunningApplications.MaxApplications, result.Count);
		Assert.Equal(RunningApplications.MaxFieldLength, result[0].Process.Length);
		Assert.Equal(RunningApplications.MaxFieldLength, result[0].Title.Length);
		Assert.Equal("proc-2", result[1].Process);
		Assert.Equal("Main Editor Window", result[1].Title);
		Assert.Equal("proc-3", result[2].Process);
		Assert.Equal("", result[2].Title);
	}

	[Fact]
	public void RunningApplications_BuildApplications_RespectsCancellation()
	{
		using var cts = new CancellationTokenSource();
		cts.Cancel();

		Assert.Throws<OperationCanceledException>(() =>
			RunningApplications.BuildApplications(new[] { (1, "proc") }, null, cts.Token));
	}
}
