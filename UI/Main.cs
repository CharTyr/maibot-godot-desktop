using System;
using global::Godot;
using MaiBot.Godot.Pet;

namespace MaiBot.Godot.UI;

public partial class Main : Control
{
	private const int DesktopMargin = 19;
	private const string Appearance = "user://appearance.cfg";
	private readonly ConfigFile _appearance = new();
	private PetActor2D _pet = null!;
	private PetChat _chat = null!;
	private Button _peek = null!;
	private Node2D _chatTip = null!;
	private Node2D _peekTip = null!;
	private OptionButton _skinChoice = null!;
	private VBoxContainer _windowControls = null!;
	private Button _windowDragButton = null!;
	private Button _windowSizeButton = null!;
	private Button _windowCloseButton = null!;
	private Window _window = null!;
	private Rect2I? _restoreBounds;
	private string _preview = "";

	public override void _EnterTree() => Theme = PetPalette.Create();

	public override void _Ready()
	{
		_pet = GetNode<PetActor2D>("%Pet");
		_chat = GetNode<PetChat>("%Chat");
		_peek = GetNode<Button>("%Peek");
		_chatTip = GetNode<Node2D>("ChatTipAnchor/Tail");
		_peekTip = GetNode<Node2D>("PeekTipAnchor/Tail");
		_skinChoice = GetNode<OptionButton>("%SkinChoice");
		_window = GetWindow();
		_window.PhysicsObjectPicking = true;
		_window.FocusExited += EndWindowDrag;
		_windowControls = GetNode<VBoxContainer>("WindowControls");
		_windowDragButton = GetNode<Button>("%WindowDragButton");
		_windowDragButton.GuiInput += OnWindowDragInput;
		_windowSizeButton = GetNode<Button>("%WindowSizeButton");
		_windowSizeButton.Pressed += ToggleWindowSize;
		_windowCloseButton = GetNode<Button>("%WindowCloseButton");
		_windowCloseButton.Pressed += CloseWindow;

		_peek.Pressed += OpenChat;
		_chat.ConversationChanged += _pet.Character.SetConversation;
		_chat.PreviewChanged += SetPreview;
		_chat.VisibilityChanged += UpdateChatControls;
		_pet.Interacted += OnPetClicked;
		_appearance.Load(Appearance);
		_skinChoice.AddItem("内置麦麦");
		_skinChoice.AddItem("橙芽与小鱼");
		var orangeSprout = _appearance.GetValue("pet", "orange_sprout", false).AsBool();
		_skinChoice.Select(orangeSprout ? 1 : 0);
		ApplySkin(orangeSprout);
		_skinChoice.ItemSelected += SelectSkin;
		UpdateChatControls();

		// The editor hosts the main window in another process via --wid.
		if (_window.IsEmbedded() || Array.IndexOf(System.Environment.GetCommandLineArgs(), "--wid") >= 0)
		{
			_windowDragButton.Disabled = true;
			_windowSizeButton.Disabled = true;
			const string hint = "关闭嵌入运行后即可使用桌面窗口控件。";
			_windowDragButton.TooltipText = hint;
			_windowSizeButton.TooltipText = hint;
			return;
		}
		if (_window.Mode == Window.ModeEnum.Windowed)
			PlaceWindowInCorner();
		UpdateWindowControls();
	}

	public override void _Process(double delta)
	{
		if (_pet.Character.State == PetState.Dragging &&
			(DisplayServer.MouseGetButtonState() & MouseButtonMask.Left) == 0)
			EndWindowDrag();
	}

	public override void _ExitTree()
	{
		if (_window is not null)
			_window.FocusExited -= EndWindowDrag;
	}

	private void SelectSkin(long index)
	{
		var orangeSprout = index == 1;
		ApplySkin(orangeSprout);
		_appearance.SetValue("pet", "orange_sprout", orangeSprout);
		_appearance.Save(Appearance);
	}

	private void ApplySkin(bool orangeSprout)
	{
		_pet.UseVisual(GD.Load<PackedScene>(orangeSprout
			? "res://Pet/Sprites/OrangeSprout/OrangeSprout.tscn"
			: "res://Pet/Builtin/BuiltinPet.tscn"));
		var left = orangeSprout ? 74 : 130;
		_windowControls.OffsetLeft = left;
		_windowControls.OffsetRight = left + 48;
	}

	private void OnPetClicked()
	{
		_chat.NotifyClick();
		ToggleChat();
	}

	private void ToggleChat()
	{
		if (_chat.Visible)
			_chat.Hide();
		else
			OpenChat();
	}

	private void OpenChat() => _chat.ShowConversation();

	private void SetPreview(string text)
	{
		_preview = text.Replace('\n', ' ').Replace('\r', ' ').Trim();
		UpdateChatControls();
	}

	private void UpdateChatControls()
	{
		_peek.Text = _preview;
		_peek.Visible = !_chat.Visible && _preview.Length > 0;
		_chatTip.Visible = _chat.Visible;
		_peekTip.Visible = _peek.Visible;

	}

	private void CloseWindow() => GetTree().Quit();

	private void PlaceWindowInCorner()
	{
		var workArea = DisplayServer.ScreenGetUsableRect(_window.CurrentScreen);
		if (!workArea.HasArea())
			return;
		var margin = new Vector2I(DesktopMargin, DesktopMargin);
		_window.InitialPosition = Window.WindowInitialPosition.Absolute;
		_window.Position = (workArea.End - _window.Size - margin).Max(workArea.Position);
	}

	private void OnWindowDragInput(InputEvent input)
	{
		if (_windowDragButton.Disabled ||
			input is not InputEventMouseButton { ButtonIndex: MouseButton.Left, Pressed: true })
			return;
		_windowDragButton.AcceptEvent();
		_pet.Character.SetDragging(true);
		_window.StartDrag();
	}

	private void EndWindowDrag() => _pet.Character.SetDragging(false);

	private void ToggleWindowSize()
	{
		if (_windowSizeButton.Disabled)
			return;

		var windowId = _window.GetWindowId();
		if (_restoreBounds is { } restoreBounds)
		{
			if (_window.Mode != Window.ModeEnum.Windowed)
				_window.Mode = Window.ModeEnum.Windowed;

			// Let the native resize notification update the viewport.
			DisplayServer.WindowSetSize(restoreBounds.Size, windowId);
			DisplayServer.WindowSetPosition(restoreBounds.Position, windowId);
			_restoreBounds = null;
		}
		else
		{
			var workArea = DisplayServer.ScreenGetUsableRect(_window.CurrentScreen);
			if (!workArea.HasArea())
				return;

			var maximizedSize = workArea.Size;
			// On Windows, an exact work-area match makes Godot block normal resizing.
			if (OperatingSystem.IsWindows() && maximizedSize.Y > 2)
				maximizedSize.Y -= 2;

			_restoreBounds = new Rect2I(
				DisplayServer.WindowGetPosition(windowId), DisplayServer.WindowGetSize(windowId));
			_window.Position = workArea.Position;
			_window.Size = maximizedSize;
		}

		UpdateWindowControls();
	}

	private void UpdateWindowControls()
	{
		var maximized = _restoreBounds.HasValue;
		_windowSizeButton.Icon = GD.Load<Texture2D>(maximized ? "res://UI/Icons/Restore.svg" : "res://UI/Icons/Maximize.svg");
		_windowSizeButton.AccessibilityName = maximized ? "还原窗口" : "最大化窗口";
		_windowSizeButton.TooltipText = maximized ? "还原窗口大小和位置" : "最大化窗口";
		_windowDragButton.Disabled = maximized || !DisplayServer.HasFeature(DisplayServer.Feature.WindowDrag);
	}
}
