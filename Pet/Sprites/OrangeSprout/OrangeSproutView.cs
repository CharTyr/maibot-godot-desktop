using global::Godot;

namespace MaiBot.Godot.Pet.Sprites;

public partial class OrangeSproutView : AnimatedSprite2D, IPetVisual
{
	private PetState _state;

	public override void _Ready() => AnimationFinished += ResumeState;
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
		Stop();
		Play("fish-hug");
	}

	private void ResumeState() => Play(_state switch
	{
		PetState.Thinking => "thinking",
		PetState.Talking => "talking",
		PetState.Dragging => "dragging",
		PetState.Crying => GD.RandRange(0, 1) == 0 ? "cry-1" : "cry-2",
		_ => "idle"
	});
}
