using global::Godot;

namespace MaiBot.Godot.Pet.Sprites;

public partial class OrangeSproutView : AnimatedSprite2D, IPetVisual
{
	private const float TransitionScale = 0.98f;

	private PetState _state;
	private Tween? _stateTransition;
	private bool _hasShownState;
	private Vector2 _restScale;

	public override void _Ready()
	{
		_restScale = Scale;
		AnimationFinished += ResumeState;
	}

	public override void _ExitTree() => AnimationFinished -= ResumeState;

	public void ShowState(PetState state)
	{
		_state = state;
		ResumeState();
	}

	public void ReactToClick()
	{
		if (_state != PetState.Idle)
			return;
		if (Animation == "fish-hug")
			Stop();
		TransitionTo("fish-hug");
	}

	private void ResumeState() => TransitionTo(_state switch
	{
		PetState.Thinking => "thinking",
		PetState.Talking => "talking",
		PetState.Dragging => "dragging",
		PetState.Crying => GD.RandRange(0, 1) == 0 ? "cry-1" : "cry-2",
		_ => "idle"
	});

	private void TransitionTo(StringName animation)
	{
		if (!_hasShownState || Animation == animation)
		{
			_hasShownState = true;
			Play(animation);
			return;
		}

		Play(animation);
		_stateTransition?.Kill();
		var halfDuration = PetActor2D.StateTransitionDuration / 2;
		_stateTransition = CreateTween();
		_stateTransition.TweenProperty(this, "scale", _restScale * TransitionScale, halfDuration);
		_stateTransition.TweenProperty(this, "scale", _restScale, halfDuration);
	}
}
