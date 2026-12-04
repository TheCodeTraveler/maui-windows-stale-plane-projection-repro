using Microsoft.Maui.Handlers;

namespace StalePlaneProjectionRepro;

public static class MauiProgram
{
	public static MauiApp CreateMauiApp()
	{
		if (ProbePage.Leg == "fix")
		{
			StalePlaneProjectionFix.Apply();
		}

		return MauiApp.CreateBuilder().UseMauiApp<ReproApp>().Build();
	}
}

public class ReproApp : Microsoft.Maui.Controls.Application
{
	protected override Microsoft.Maui.Controls.Window CreateWindow(IActivationState? activationState) => new(new ProbePage());
}

// User-code form of the recommended fix: the else-branch of MAUI's UpdateTransformation never clears Projection.
public static class StalePlaneProjectionFix
{
	static readonly string[] transformKeys =
	[
		nameof(IView.RotationX), nameof(IView.RotationY), nameof(IView.Rotation),
		nameof(IView.Scale), nameof(IView.ScaleX), nameof(IView.ScaleY),
		nameof(IView.TranslationX), nameof(IView.TranslationY),
		nameof(IView.AnchorX), nameof(IView.AnchorY),
	];

	public static void Apply()
	{
		foreach (var key in transformKeys)
		{
			ViewHandler.ViewMapper.AppendToMapping(key, static (handler, view) =>
			{
				if (view.RotationX == 0 && view.RotationY == 0
					&& (handler.ContainerView ?? handler.PlatformView) is Microsoft.UI.Xaml.FrameworkElement { Projection: Microsoft.UI.Xaml.Media.PlaneProjection } element)
				{
					element.Projection = null;
				}
			});
		}
	}
}
