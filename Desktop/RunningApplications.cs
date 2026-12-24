using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;
using MaiBot.Connection.DesktopPet;

namespace MaiBot.Godot.Desktop;

internal static class RunningApplications
{
	internal const int MaxApplications = 10_000;
	internal const int MaxFieldLength = 4096;

	public static IReadOnlyList<DesktopPetApplication> Read(CancellationToken cancellationToken)
	{
		cancellationToken.ThrowIfCancellationRequested();
		var windowTitles = OperatingSystem.IsWindows()
			? ReadWindowTitlesWindows(cancellationToken)
			: null;

		var processes = Process.GetProcesses();
		try
		{
			return BuildApplications(processes, windowTitles, cancellationToken);
		}
		finally
		{
			foreach (var process in processes)
				process.Dispose();
		}
	}

	internal static IReadOnlyList<DesktopPetApplication> BuildApplications(
		IReadOnlyList<(int Pid, string Name)> processes,
		IReadOnlyDictionary<int, string>? windowTitles,
		CancellationToken cancellationToken)
	{
		cancellationToken.ThrowIfCancellationRequested();
		var count = Math.Min(processes.Count, MaxApplications);
		var items = new List<DesktopPetApplication>(count);
		for (var i = 0; i < count; i++)
		{
			cancellationToken.ThrowIfCancellationRequested();
			var (pid, name) = processes[i];
			var title = windowTitles is not null && windowTitles.TryGetValue(pid, out var found) ? found : "";
			items.Add(new DesktopPetApplication(LimitField(name), LimitField(title)));
		}
		return items;
	}

	private static IReadOnlyList<DesktopPetApplication> BuildApplications(
		Process[] processes,
		IReadOnlyDictionary<int, string>? windowTitles,
		CancellationToken cancellationToken)
	{
		var count = Math.Min(processes.Length, MaxApplications);
		var items = new List<DesktopPetApplication>(count);
		for (var i = 0; i < count; i++)
		{
			cancellationToken.ThrowIfCancellationRequested();
			var process = processes[i];
			try
			{
				var pid = process.Id;
				var name = process.ProcessName;
				var title = windowTitles is not null && windowTitles.TryGetValue(pid, out var found) ? found : "";
				items.Add(new DesktopPetApplication(LimitField(name), LimitField(title)));
			}
			catch (InvalidOperationException)
			{
				// A process can exit after the snapshot was taken.
			}
			catch (Win32Exception)
			{
				// Protected system processes may deny metadata queries.
			}
		}
		return items;
	}

	private static Dictionary<int, string> ReadWindowTitlesWindows(CancellationToken cancellationToken)
	{
		var titles = new Dictionary<int, string>();
		var buffer = new char[MaxFieldLength + 1];
		Exception? callbackError = null;

		NativeMethods.EnumWindowsProc callback = (hWnd, _) =>
		{
			if (cancellationToken.IsCancellationRequested)
				return false;
			try
			{
				if (!NativeMethods.IsWindowVisible(hWnd))
					return true;
				if (NativeMethods.GetWindow(hWnd, NativeMethods.GwOwner) != 0)
					return true;

				_ = NativeMethods.GetWindowThreadProcessId(hWnd, out var rawPid);
				var pid = unchecked((int)rawPid);
				if (pid <= 0 || titles.ContainsKey(pid))
					return true;

				var length = NativeMethods.GetWindowTextLengthW(hWnd);
				if (length <= 0)
					return true;

				var maxChars = Math.Min(length, MaxFieldLength) + 1;
				var copied = NativeMethods.GetWindowTextW(hWnd, buffer, maxChars);
				if (copied > 0)
					titles[pid] = new string(buffer, 0, Math.Min(copied, MaxFieldLength));
			}
			catch (Exception exception)
			{
				callbackError = exception;
				return false;
			}
			return true;
		};

		NativeMethods.EnumWindows(callback, 0);
		GC.KeepAlive(callback);
		if (callbackError is not null)
			throw callbackError;
		cancellationToken.ThrowIfCancellationRequested();
		return titles;
	}

	private static string LimitField(string? value)
	{
		if (string.IsNullOrEmpty(value))
			return "";
		if (value.Length <= MaxFieldLength)
			return value;
		var take = char.IsHighSurrogate(value[MaxFieldLength - 1]) ? MaxFieldLength - 1 : MaxFieldLength;
		return value[..take];
	}

	private static class NativeMethods
	{
		internal const uint GwOwner = 4;

		internal delegate bool EnumWindowsProc(nint hWnd, nint lParam);

		[DllImport("user32.dll")]
		[return: MarshalAs(UnmanagedType.Bool)]
		internal static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, nint lParam);

		[DllImport("user32.dll")]
		[return: MarshalAs(UnmanagedType.Bool)]
		internal static extern bool IsWindowVisible(nint hWnd);

		[DllImport("user32.dll")]
		internal static extern nint GetWindow(nint hWnd, uint uCmd);

		[DllImport("user32.dll")]
		internal static extern uint GetWindowThreadProcessId(nint hWnd, out uint lpdwProcessId);

		[DllImport("user32.dll", EntryPoint = "GetWindowTextLengthW", ExactSpelling = true)]
		internal static extern int GetWindowTextLengthW(nint hWnd);

		[DllImport("user32.dll", EntryPoint = "GetWindowTextW", CharSet = CharSet.Unicode, ExactSpelling = true)]
		internal static extern int GetWindowTextW(nint hWnd, [Out] char[] lpString, int nMaxCount);
	}
}
