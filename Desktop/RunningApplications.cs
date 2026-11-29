using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Threading;
using MaiBot.Connection.DesktopPet;

namespace MaiBot.Godot.Desktop;

internal static class RunningApplications
{
	private const int MaxApplications = 10_000;
	private const int MaxFieldLength = 4096;

	public static IReadOnlyList<DesktopPetApplication> Read(CancellationToken cancellationToken)
	{
		cancellationToken.ThrowIfCancellationRequested();
		var processes = Process.GetProcesses();
		try
		{
			if (processes.Length > MaxApplications)
				throw new InvalidOperationException("运行中的进程数量超出 MaiBot 的查询限制");

			var items = new List<DesktopPetApplication>(processes.Length);
			foreach (var process in processes)
			{
				cancellationToken.ThrowIfCancellationRequested();
				try
				{
					var name = process.ProcessName;
					var title = OperatingSystem.IsWindows() ? process.MainWindowTitle : "";
					items.Add(new DesktopPetApplication(LimitField(name), LimitField(title)));
				}
				catch (InvalidOperationException)
				{
					// A process can exit after the snapshot was taken.
				}
			}
			return items;
		}
		finally
		{
			foreach (var process in processes)
				process.Dispose();
		}
	}

	private static string LimitField(string value) =>
		value.Length <= MaxFieldLength ? value : value[..MaxFieldLength];
}
