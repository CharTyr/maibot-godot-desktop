using global::Godot;

namespace MaiBot.Godot.UI;

internal static class PetPalette
{
	private static readonly Color Ink = new("#382921");
	private static readonly Color Muted = new("#745843");

	public static Theme Create()
	{
		var theme = new Theme
		{
			DefaultFont = new SystemFont
			{
				FontNames = new[] { "Microsoft YaHei UI", "PingFang SC", "Noto Sans CJK SC", "Arial" }
			},
			DefaultFontSize = 17
		};
		theme.SetColor("font_color", "Label", Ink);
		theme.SetStylebox("panel", "PanelContainer", Box("#fff8ed", "#614435", 17, 18, 14));
		foreach (var type in new[] { "Button", "OptionButton" })
		{
			theme.SetColor("font_color", type, Ink);
			theme.SetColor("font_hover_color", type, Ink);
			theme.SetColor("font_pressed_color", type, Ink);
			theme.SetColor("font_focus_color", type, Ink);
			theme.SetColor("font_disabled_color", type, new Color("#826f5e"));
			theme.SetStylebox("normal", type, Box("#f6e8d5", "#b99170", 8, 13, 7));
			theme.SetStylebox("hover", type, Box("#f7dbc0", "#a67956", 8, 13, 7));
			theme.SetStylebox("pressed", type, Box("#f0c89f", "#805c3e", 8, 13, 7));
			theme.SetStylebox("disabled", type, Box("#efeadf", "#d7cbbd", 8, 13, 7));
			theme.SetStylebox("focus", type, Focus());
		}
		var switchHoverPressed = Box("#f4d8bb", "#a67956", 8, 13, 7);
		theme.SetColor("font_hover_pressed_color", "CheckButton", Ink);
		theme.SetStylebox("hover_pressed", "CheckButton", switchHoverPressed);
		theme.SetTypeVariation("SettingsSwitch", "CheckButton");
		theme.SetColor("font_hover_pressed_color", "SettingsSwitch", Ink);
		theme.SetStylebox("hover_pressed", "SettingsSwitch", switchHoverPressed);
		var checkBox = new StyleBoxEmpty { ContentMarginLeft = 6, ContentMarginRight = 6 };
		theme.SetColor("font_hover_pressed_color", "CheckBox", Ink);
		theme.SetStylebox("normal", "CheckBox", checkBox);
		theme.SetStylebox("pressed", "CheckBox", checkBox);
		theme.SetStylebox("disabled", "CheckBox", checkBox);
		var checkBoxHover = Box("#f6e8d5", "#f6e8d5", 6, 6, 0);
		theme.SetStylebox("hover", "CheckBox", checkBoxHover);
		theme.SetStylebox("hover_pressed", "CheckBox", checkBoxHover);
		theme.SetTypeVariation("SendButton", "Button");
		theme.SetStylebox("normal", "SendButton", Box("#efb482", "#925b31", 8, 17, 8));
		theme.SetStylebox("hover", "SendButton", Box("#f3c49d", "#925b31", 8, 17, 8));
		theme.SetStylebox("pressed", "SendButton", Box("#e5a36d", "#804e2a", 8, 17, 8));
		theme.SetColor("font_color", "LineEdit", Ink);
		theme.SetColor("font_uneditable_color", "LineEdit", Muted);
		theme.SetColor("font_placeholder_color", "LineEdit", Muted);
		theme.SetColor("caret_color", "LineEdit", Ink);
		theme.SetColor("selection_color", "LineEdit", new Color("#f1c599"));
		theme.SetColor("font_selected_color", "LineEdit", Ink);
		theme.SetStylebox("normal", "LineEdit", Box("#fffcf7", "#b99170", 8, 12, 8));
		theme.SetStylebox("read_only", "LineEdit", Box("#f5eee4", "#d7cbbd", 8, 12, 8));
		theme.SetStylebox("focus", "LineEdit", Focus());
		theme.SetStylebox("slider", "HSlider", Box("#f1dfc9", "#dcc6ad", 5, 0, 3));
		theme.SetStylebox("grabber_area", "HSlider", Box("#e2b183", "#c78f5f", 5, 0, 3));
		theme.SetStylebox("grabber_area_highlight", "HSlider", Box("#e8bd92", "#b98251", 5, 0, 3));
		var knob = new GradientTexture2D
		{
			Width = 16,
			Height = 16,
			Fill = GradientTexture2D.FillEnum.Radial,
			FillFrom = new Vector2(0.5f, 0.5f),
			FillTo = new Vector2(1f, 0.5f),
			Gradient = new Gradient
			{
				Colors = new[]
				{
					new Color("#fbe9d4"), new Color("#e5b183"), new Color("#a86a3c"), new Color("#a86a3c00")
				},
				Offsets = new[] { 0f, 0.55f, 0.85f, 1f }
			}
		};
		theme.SetIcon("grabber", "HSlider", knob);
		theme.SetIcon("grabber_highlight", "HSlider", knob);
		theme.SetIcon("grabber_disabled", "HSlider", knob);
		theme.SetStylebox("panel", "PopupMenu", Box("#fff8ed", "#a67956", 10, 10, 6));
		theme.SetColor("font_color", "PopupMenu", Ink);
		theme.SetColor("font_hover_color", "PopupMenu", Ink);
		theme.SetColor("font_disabled_color", "PopupMenu", Muted);
		theme.SetStylebox("hover", "PopupMenu", Box("#f7dbc0", "#f7dbc0", 5, 5, 2));
		theme.SetStylebox("scroll", "VScrollBar", new StyleBoxEmpty());
		theme.SetStylebox("grabber", "VScrollBar", Box("#d4ae8d", "#d4ae8d", 4, 2, 0));
		theme.SetStylebox("grabber_highlight", "VScrollBar", Box("#bc8d69", "#bc8d69", 4, 2, 0));
		return theme;
	}

	public static StyleBoxFlat Box(string fill, string border, int radius, int horizontal, int vertical)
	{
		var box = new StyleBoxFlat { BgColor = new Color(fill), BorderColor = new Color(border) };
		box.SetBorderWidthAll(1);
		box.SetCornerRadiusAll(radius);
		box.ContentMarginLeft = box.ContentMarginRight = horizontal;
		box.ContentMarginTop = box.ContentMarginBottom = vertical;
		return box;
	}

	private static StyleBoxFlat Focus()
	{
		var box = Box("#00000000", "#ab5927", 8, 0, 0);
		box.DrawCenter = false;
		box.SetBorderWidthAll(2);
		return box;
	}
}
