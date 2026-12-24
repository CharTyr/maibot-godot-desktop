using System;
using global::Godot;
using MaiBot.Godot.Pet;

namespace MaiBot.Godot.UI;

public partial class Main : Control
{
	private const int DesktopMargin = 19;
	private static readonly Vector2I MinimumWindowSize = new(500, 630);
	private const string Appearance = "user://appearance.cfg";
	private const float BasePetScale = 1.68f;
	private const float WindowControlsWidth = 48f;
	private const float WindowControlsMinLeft = 72f;
	private const float WindowControlsEdgeMargin = 8f;

	// Height the sprite occupies above its anchor at 100%, used to keep the bubbles clear of the pet.
	private const float PetHeadroom = 170f;
	private readonly ConfigFile _appearance = new();
	private PetActor2D _pet = null!;
	private PetChat _chat = null!;
	private Button _peek = null!;
	private Node2D _chatTip = null!;
	private Node2D _peekTip = null!;
	private OptionButton _skinChoice = null!;
	private HSlider _petSize = null!;
	private Label _petSizeValue = null!;
	private VBoxContainer _windowControls = null!;
	private Button _windowDragButton = null!;
	private Button _windowCloseButton = null!;
	private Control _resizeTopLeft = null!;
	private Window _window = null!;
	private bool _orangeSprout;
	private bool _canResize;
	private bool _draggingPetSize;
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
		_windowCloseButton.MouseEntered += () => _pet.Character.SetCrying(_orangeSprout);
		_windowCloseButton.MouseExited += () => _pet.Character.SetCrying(false);
		_resizeTopLeft = GetNode<Control>("%ResizeTopLeft");
		BindResizeGrip(_resizeTopLeft, DisplayServer.WindowResizeEdge.TopLeft);

		_peek.Pressed += OpenChat;
		_chat.ConversationChanged += _pet.Character.SetConversation;
		_chat.PreviewChanged += SetPreview;
		_chat.VisibilityChanged += UpdateChatControls;
		_chat.PageChanged += ApplyPetSize;
		_pet.Interacted += OnPetClicked;
		_appearance.Load(Appearance);
		_petSize = GetNode<HSlider>("%PetSize");
		_petSizeValue = GetNode<Label>("%PetSizeValue");
		_petSize.SetValueNoSignal(Math.Clamp(
			_appearance.GetValue("pet", "size", 1.0).AsDouble(), _petSize.MinValue, _petSize.MaxValue));
		_petSize.DragStarted += OnPetSizeDragStarted;
		_petSize.DragEnded += OnPetSizeDragEnded;
		_petSize.ValueChanged += OnPetSizeChanged;
		GetViewport().SizeChanged += ApplyPetSize;
		_skinChoice.AddItem("内置麦麦");
		_skinChoice.AddItem("橙芽与小鱼");
		var orangeSprout = _appearance.GetValue("pet", "orange_sprout", false).AsBool();
		_skinChoice.Select(orangeSprout ? 1 : 0);
		ApplySkin(orangeSprout);
		_skinChoice.ItemSelected += SelectSkin;

		// The editor hosts the main window in another process via --wid.
		var embedded = _window.IsEmbedded() || Array.IndexOf(System.Environment.GetCommandLineArgs(), "--wid") >= 0;
		var supportsWindowInteraction = !embedded && DisplayServer.HasFeature(DisplayServer.Feature.WindowDrag);
		_windowDragButton.Disabled = !supportsWindowInteraction;
		_canResize = supportsWindowInteraction && !_window.Unresizable;
		UpdateChatControls();
		alwaysOnTop.Disabled = embedded;
		alwaysOnTop.SetPressedNoSignal(_appearance.GetValue("window", "always_on_top", false).AsBool());
		if (embedded)
			return;

		_window.MinSize = MinimumWindowSize;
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
		if (_draggingPetSize)
		{
			_draggingPetSize = false;
			SavePetSize(_petSize.Value);
		}
		var viewport = GetViewport();
		if (viewport is not null)
			viewport.SizeChanged -= ApplyPetSize;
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
		_orangeSprout = orangeSprout;
		_pet.UseVisual(GD.Load<PackedScene>(orangeSprout
			? "res://Pet/Sprites/OrangeSprout/OrangeSprout.tscn"
			: "res://Pet/Builtin/BuiltinPet.tscn"));
		_pet.Character.SetCrying(orangeSprout && _windowCloseButton.IsHovered());
		ApplyPetSize();
	}

	private void OnPetSizeDragStarted() => _draggingPetSize = true;

	private void OnPetSizeDragEnded(bool valueChanged)
	{
		_draggingPetSize = false;
		if (valueChanged)
			SavePetSize(_petSize.Value);
	}

	private void OnPetSizeChanged(double size)
	{
		ApplyPetSize();
		if (!_draggingPetSize)
			SavePetSize(size);
	}

	private void SavePetSize(double size)
	{
		_appearance.SetValue("pet", "size", size);
		_appearance.Save(Appearance);
	}

	private void ApplyPetSize()
	{
		var size = (float)_petSize.Value;
		_pet.Scale = new Vector2(BasePetScale, BasePetScale) * size;
		_petSizeValue.Text = $"{Math.Round(size * 100)}%";

		// Scale WindowControls horizontal offset with PetSize so buttons stay clear of the pet.
		var baseControlsLeft = _orangeSprout ? 96f : 130f;
		var halfViewportWidth = MathF.Floor(GetViewportRect().Size.X * 0.5f);
		var maxControlsLeft = MathF.Max(baseControlsLeft, halfViewportWidth - WindowControlsWidth - WindowControlsEdgeMargin);
		var controlsLeft = Math.Clamp(MathF.Round(baseControlsLeft * size), WindowControlsMinLeft, maxControlsLeft);
		_windowControls.OffsetLeft = controlsLeft;
		_windowControls.OffsetRight = controlsLeft + WindowControlsWidth;

		// Reserve space above the taller sprite's one-shot animations and above the scaled pet.
		// The settings page needs the taller panel more than the pet does, so it keeps the base height.
		var skinLift = _orangeSprout ? 12f : 0f;
		var sizeLift = _chat.SettingsVisible ? 0f : Mathf.Round((size - 1) * PetHeadroom);
		var lift = skinLift + sizeLift;
		_chat.OffsetTop = 22 - skinLift;
		_chat.OffsetBottom = -218 - lift;
		_chatTip.Position = new Vector2(0, -lift);
		_peek.OffsetTop = -251 - lift;
		_peek.OffsetBottom = -208 - lift;
		_peekTip.Position = new Vector2(0, -lift);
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
		_resizeTopLeft.Visible = _canResize && _chat.Visible;
	}

	private void BindResizeGrip(Control grip, DisplayServer.WindowResizeEdge edge)
	{
		grip.MouseDefaultCursorShape = CursorShape.Fdiagsize;
		grip.GuiInput += input =>
		{
			if (input is not InputEventMouseButton { ButtonIndex: MouseButton.Left, Pressed: true })
				return;
			grip.AcceptEvent();
			_window.StartResize(edge);
		};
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
