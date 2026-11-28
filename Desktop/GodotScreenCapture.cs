using System;
using System.Threading;
using System.Threading.Tasks;
using global::Godot;

namespace MaiBot.Godot.Desktop;

internal sealed class GodotScreenCapture(Action<Action> enqueueOnMainThread) : IScreenCapture
{
	private const int MaxEdge = 1920;
	private const int MaxPngBytes = 16 * 1024 * 1024;

	public bool IsSupported { get; } = OperatingSystem.IsWindows() && DisplayServer.GetName() == "Windows";

	public async Task<CapturedScreen> CaptureAsync(CancellationToken cancellationToken)
	{
		if (!IsSupported)
			throw new InvalidOperationException("当前桌面不支持截屏。");

		var frame = new TaskCompletionSource<(Image Pixels, DateTimeOffset CapturedAt)>(
			TaskCreationOptions.RunContinuationsAsynchronously);
		using var registration = cancellationToken.Register(() => frame.TrySetCanceled(cancellationToken));
		enqueueOnMainThread(() =>
		{
			if (frame.Task.IsCompleted)
				return;
			try
			{
				var image = DisplayServer.ScreenGetImage(DisplayServer.GetPrimaryScreen());
				if (image is null)
					throw new InvalidOperationException("无法读取主屏画面。");
				if (!frame.TrySetResult((image, DateTimeOffset.UtcNow)))
					image.Dispose();
			}
			catch (Exception exception)
			{
				frame.TrySetException(exception);
			}
		});

		var (pixels, capturedAt) = await frame.Task.ConfigureAwait(false);
		using (pixels)
		{
			return await Task.Run(() => Encode(pixels, capturedAt, cancellationToken), cancellationToken)
				.ConfigureAwait(false);
		}
	}

	private static CapturedScreen Encode(Image image, DateTimeOffset capturedAt, CancellationToken cancellationToken)
	{
		cancellationToken.ThrowIfCancellationRequested();
		if (image.IsEmpty())
			throw new InvalidOperationException("无法读取主屏画面。");

		var width = image.GetWidth();
		var height = image.GetHeight();
		var longest = Math.Max(width, height);
		image.Convert(Image.Format.Rgb8);
		if (longest > MaxEdge)
		{
			var scale = (double)MaxEdge / longest;
			image.Resize(Math.Max(1, (int)Math.Round(width * scale)),
				Math.Max(1, (int)Math.Round(height * scale)), Image.Interpolation.Lanczos);
		}

		cancellationToken.ThrowIfCancellationRequested();
		var png = image.SavePngToBuffer();
		cancellationToken.ThrowIfCancellationRequested();
		if (png.Length is 0 or > MaxPngBytes)
			throw new InvalidOperationException("截图编码失败或超出 MaiBot 的大小限制。");

		return new CapturedScreen(png, capturedAt);
	}
}
