using System.Globalization;
using System.Text.Json;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Media;

namespace StalePlaneProjectionRepro;

public sealed record SubjectResult(
	string Name,
	string PlatformView,
	double ActualWidth,
	string Projection,
	double ProjectionRotationX,
	double ProjectionRotationY,
	double ProjectionGlobalOffsetX,
	string RenderTransform,
	bool RenderTransformIsIdentity,
	double CompositeTranslateX,
	double EffectiveTranslateX);

public class ProbePage : ContentPage
{
	const double ScaleValue = 0.5;
	const double TranslationValue = 50;
	const double RotationValue = 30;
	static readonly TimeSpan propagationDelay = TimeSpan.FromMilliseconds(150);

	public static readonly string Leg = Environment.GetEnvironmentVariable("REPRO_LEG") ?? "";
	static readonly string outputDirectory = Path.GetFullPath(Environment.GetEnvironmentVariable("REPRO_OUT_DIR") ?? Path.Combine(AppContext.BaseDirectory, "results"));

	static readonly string[] subjectNames = Leg == "control"
		? ["fresh-scale-no-rotation", "fresh-translation-no-rotation", "rotate-y-only-back-to-zero", "rotate-x-only-back-to-zero"]
		: ["scale-rotate-y-back-to-zero", "scale-rotate-x-back-to-zero", "translation-rotate-y-back-to-zero"];

	public ProbePage()
	{
		var layout = new VerticalStackLayout { WidthRequest = 300, Spacing = 20, Padding = 40 };
		Content = layout;

		Loaded += async (_, _) =>
		{
			Directory.CreateDirectory(outputDirectory);
			File.WriteAllText(Path.Combine(outputDirectory, "started.txt"), DateTime.UtcNow.ToString("O", CultureInfo.InvariantCulture));

			var results = new List<SubjectResult>();
			var error = "";
			try
			{
				foreach (var name in subjectNames)
				{
					results.Add(await RunSubjectAsync(layout, name));
				}
			}
			catch (Exception exception)
			{
				error = exception.ToString();
			}

			WriteResults(results, error);
			Environment.Exit(0);
		};
	}

	static async Task<SubjectResult> RunSubjectAsync(VerticalStackLayout layout, string name)
	{
		var label = new Label { Text = name, HorizontalOptions = LayoutOptions.Start };

		// Fresh views set their final values before the handler exists, so the platform view is built in one pass.
		if (name == "fresh-scale-no-rotation")
		{
			label.Scale = ScaleValue;
			label.RotationY = 0;
		}
		else if (name == "fresh-translation-no-rotation")
		{
			label.TranslationX = TranslationValue;
			label.RotationY = 0;
		}

		layout.Add(label);
		await WaitForHandlerAsync(label);

		switch (name)
		{
			case "scale-rotate-y-back-to-zero":
				label.Scale = ScaleValue;
				await SetAsync(() => label.RotationY = RotationValue);
				await SetAsync(() => label.RotationY = 0);
				break;
			case "scale-rotate-x-back-to-zero":
				label.Scale = ScaleValue;
				await SetAsync(() => label.RotationX = RotationValue);
				await SetAsync(() => label.RotationX = 0);
				break;
			case "translation-rotate-y-back-to-zero":
				label.TranslationX = TranslationValue;
				await SetAsync(() => label.RotationY = RotationValue);
				await SetAsync(() => label.RotationY = 0);
				break;
			case "rotate-y-only-back-to-zero":
				await SetAsync(() => label.RotationY = RotationValue);
				await SetAsync(() => label.RotationY = 0);
				break;
			case "rotate-x-only-back-to-zero":
				await SetAsync(() => label.RotationX = RotationValue);
				await SetAsync(() => label.RotationX = 0);
				break;
			default:
				await Task.Delay(propagationDelay);
				break;
		}

		return Measure(name, label);
	}

	static async Task SetAsync(Action change)
	{
		change();
		await Task.Delay(propagationDelay);
	}

	static async Task WaitForHandlerAsync(Label label)
	{
		var deadline = DateTime.UtcNow.AddSeconds(20);
		while (DateTime.UtcNow < deadline)
		{
			if ((label.Handler?.ContainerView ?? label.Handler?.PlatformView) is FrameworkElement { ActualWidth: > 0 })
			{
				return;
			}

			await Task.Delay(100);
		}

		throw new TimeoutException("The Label never got a rendered platform view.");
	}

	static SubjectResult Measure(string name, Label label)
	{
		// Measure what MAUI transforms; a wrapper would mean this is not the plain Label the repro claims.
		var element = (FrameworkElement)(label.Handler!.ContainerView ?? label.Handler.PlatformView)!;
		if (element is not Microsoft.UI.Xaml.Controls.TextBlock)
		{
			throw new InvalidOperationException($"Expected a TextBlock but MAUI transforms a {element.GetType().FullName}.");
		}

		var plane = element.Projection as PlaneProjection;
		var composite = element.RenderTransform as CompositeTransform;
		var projectionOffsetX = plane?.GlobalOffsetX ?? 0;
		var compositeTranslateX = composite?.TranslateX ?? 0;
		return new SubjectResult(
			name,
			element.GetType().FullName ?? "",
			element.ActualWidth,
			element.Projection?.GetType().Name ?? "none",
			plane?.RotationX ?? 0,
			plane?.RotationY ?? 0,
			projectionOffsetX,
			element.RenderTransform?.GetType().Name ?? "none",
			// WinUI reads a null RenderTransform back as an identity MatrixTransform.
			element.RenderTransform is null or MatrixTransform { Matrix: { M11: 1, M12: 0, M21: 0, M22: 1, OffsetX: 0, OffsetY: 0 } },
			compositeTranslateX,
			projectionOffsetX + compositeTranslateX);
	}

	static void WriteResults(List<SubjectResult> subjectResults, string error)
	{
		var json = JsonSerializer.Serialize(new { leg = Leg, error, subjects = subjectResults }, new JsonSerializerOptions { WriteIndented = true });
		File.WriteAllText(Path.Combine(outputDirectory, "results.json"), json);
		Console.WriteLine($"REPRO-RESULT leg={Leg} subjects={subjectResults.Count} error={(error.Length > 0 ? "yes" : "no")}");
		Console.Out.Flush();
	}
}
