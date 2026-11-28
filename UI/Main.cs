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
	private Button _windowCloseButton = null!;
	private Window _window = null!;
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
		var alwaysOnTop = GetNode<CheckButton>("%AlwaysOnTop");
		_window = GetWindow();
		_window.PhysicsObjectPicking = true;
		_window.FocusExited += EndWindowDrag;
		_windowControls = GetNode<VBoxContainer>("WindowControls");
		_windowDragButton = GetNode<Button>("%WindowDragButton");
		_windowDragButton.GuiInput += OnWindowDragInput;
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
		var embedded = _window.IsEmbedded() || Array.IndexOf(System.Environment.GetCommandLineArgs(), "--wid") >= 0;
		_windowDragButton.Disabled = embedded || !DisplayServer.HasFeature(DisplayServer.Feature.WindowDrag);
		alwaysOnTop.Disabled = embedded;
		alwaysOnTop.SetPressedNoSignal(_appearance.GetValue("window", "always_on_top", false).AsBool());
		if (embedded)
			return;

		_window.AlwaysOnTop = alwaysOnTop.ButtonPressed;
		alwaysOnTop.Toggled += SetAlwaysOnTop;
		if (_window.Mode == Window.ModeEnum.Windowed)
			PlaceWindowInCorner();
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

	private void SetAlwaysOnTop(bool enabled)
	{
		_window.AlwaysOnTop = enabled;
		_appearance.SetValue("window", "always_on_top", enabled);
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
}
