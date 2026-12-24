using System;
using global::Godot;

namespace MaiBot.Godot.Pet;

public interface IPetVisual
{
	void ShowState(PetState state);
	void ReactToClick();
}

public partial class PetActor2D : Node2D
{
	internal const double StateTransitionDuration = 0.25;

	private Node2D? _viewNode;
	private IPetVisual? _view;
	[Export] public PackedScene VisualScene { get; set; } = null!;

	public PetCharacter Character { get; } = new();
	public event Action? Interacted;

	public override void _Ready()
	{
		Character.StateChanged += OnStateChanged;
		GetNode<Area2D>("Interaction").InputEvent += OnInteraction;
		if (_viewNode is null && VisualScene is not null)
			Callable.From(EnsureViewInstalled).CallDeferred();
	}

	public override void _ExitTree()
	{
		Character.StateChanged -= OnStateChanged;
		GetNode<Area2D>("Interaction").InputEvent -= OnInteraction;
	}

	public void UseVisual(PackedScene scene)
	{
		if (_viewNode is not null && VisualScene == scene)
			return;
		VisualScene = scene;
		if (IsNodeReady())
			InstallView();
	}

	public void Interact()
	{
		_view?.ReactToClick();
		Interacted?.Invoke();
	}

	private void EnsureViewInstalled()
	{
		if (IsInsideTree() && _viewNode is null && VisualScene is not null)
			InstallView();
	}

	private void InstallView()
	{
		if (_viewNode is not null)
		{
			RemoveChild(_viewNode);
			_viewNode.QueueFree();
		}
		_viewNode = VisualScene.Instantiate<Node2D>();
		AddChild(_viewNode);
		_view = (IPetVisual)_viewNode.GetNode("Skin");
		_view.ShowState(Character.State);
	}

	private void OnStateChanged(PetState state) => _view?.ShowState(state);

	private void OnInteraction(Node viewport, InputEvent input, long shape)
	{
		if (input is not InputEventMouseButton { ButtonIndex: MouseButton.Left, Pressed: true })
			return;
		GetViewport().SetInputAsHandled();
		Interact();
	}
}
