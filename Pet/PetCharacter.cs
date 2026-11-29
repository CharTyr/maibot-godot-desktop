using System;

namespace MaiBot.Godot.Pet;

public enum PetState { Idle, Thinking, Talking, Dragging, Crying }

public sealed class PetCharacter
{
	private bool _thinking;
	private bool _talking;
	private bool _dragging;
	private bool _crying;

	public PetState State { get; private set; }
	public event Action<PetState>? StateChanged;

	public void SetConversation(bool thinking, bool talking)
	{
		_thinking = thinking;
		_talking = talking;
		UpdateState();
	}

	public void SetDragging(bool dragging)
	{
		_dragging = dragging;
		UpdateState();
	}

	public void SetCrying(bool crying)
	{
		_crying = crying;
		UpdateState();
	}

	private void UpdateState()
	{
		var next = (_dragging, _crying, _talking, _thinking) switch
		{
			(true, _, _, _) => PetState.Dragging,
			(_, true, _, _) => PetState.Crying,
			(_, _, true, _) => PetState.Talking,
			(_, _, _, true) => PetState.Thinking,
			_ => PetState.Idle
		};
		if (State == next)
			return;

		State = next;
		StateChanged?.Invoke(State);
	}
}
