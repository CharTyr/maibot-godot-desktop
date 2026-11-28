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
		theme.SetTypeVariation("SettingsSwitch", "CheckButton");
		theme.SetColor("font_hover_pressed_color", "SettingsSwitch", Ink);
		theme.SetStylebox("hover_pressed", "SettingsSwitch", Box("#f4d8bb", "#a67956", 8, 13, 7));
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
