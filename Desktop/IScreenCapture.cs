using System;
using System.Threading;
using System.Threading.Tasks;

namespace MaiBot.Godot.Desktop;

internal sealed record CapturedScreen(byte[] Png, DateTimeOffset CapturedAt);

internal interface IScreenCapture
{
	bool IsSupported { get; }
	Task<CapturedScreen> CaptureAsync(CancellationToken cancellationToken);
}
