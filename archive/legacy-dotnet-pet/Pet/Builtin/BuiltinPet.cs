using global::Godot;

namespace MaiBot.Godot.Pet.Builtin;

public partial class BuiltinPet : Node2D, IPetVisual
{
	private Node2D _pose = null!;
	private Node2D _leaves = null!;
	private Node2D _leftEye = null!;
	private Node2D _rightEye = null!;
	private Node2D _leftPupil = null!;
	private Node2D _rightPupil = null!;
	private Node2D _mouth = null!;
	private Timer _blinkTimer = null!;
	private Vector2 _poseOrigin;
	private Tween _bob = null!;
	private Tween _tailWag = null!;
	private Tween? _stateTransition;
	private Tween? _stateMotion;
	private Tween? _clickMotion;
	private PetState _state;
	private float _dragBlend;

	public override void _Ready()
	{
		_pose = GetNode<Node2D>("%Pose");
		_poseOrigin = _pose.Position;
		_leaves = GetNode<Node2D>("%Leaves");
		_leftEye = GetNode<Node2D>("%LeftEye");
		_rightEye = GetNode<Node2D>("%RightEye");
		_leftPupil = _leftEye.GetNode<Node2D>("Pupil");
		_rightPupil = _rightEye.GetNode<Node2D>("Pupil");
		_mouth = GetNode<Node2D>("%Mouth");
		_blinkTimer = GetNode<Timer>("BlinkTimer");
		_blinkTimer.Timeout += Blink;

		_bob = Oscillate(GetNode<Node2D>("Float"), "position:y", 0, -4, 1.6);
		_tailWag = Oscillate(GetNode<Node2D>("%Tail"), "rotation_degrees", -7, 8, 0.9);
		Oscillate(GetNode<Node2D>("%Sprout"), "rotation_degrees", -5, 6, 1.3);
		ScheduleBlink();
	}

	public override void _ExitTree()
	{
		if (_blinkTimer is not null)
			_blinkTimer.Timeout -= Blink;
	}

	public void ReactToClick()
	{
		if (_state == PetState.Dragging)
			return;

		_clickMotion?.Kill();
		_clickMotion = CreateTween().SetTrans(Tween.TransitionType.Sine).SetEase(Tween.EaseType.InOut);
		_clickMotion.TweenProperty(_pose, "scale", new Vector2(1.09f, 0.88f), 0.12);
		_clickMotion.TweenProperty(_pose, "scale", Vector2.One, 0.26);
	}

	public void ShowState(PetState state)
	{
		_state = state;
		_stateTransition?.Kill();
		_stateMotion?.Kill();
		_stateMotion = null;

		var duration = PetActor2D.StateTransitionDuration;
		var dragTarget = state == PetState.Dragging ? 1f : 0f;
		var pupilTarget = state == PetState.Thinking ? new Vector2(1, -2.2f) : Vector2.Zero;
		var mouthTarget = state == PetState.Talking ? 0.82f : 1f;
		_stateTransition = CreateTween().SetParallel();
		_stateTransition.TweenMethod(Callable.From<float>(ApplyDragBlend), _dragBlend, dragTarget, duration);
		_stateTransition.TweenProperty(_leftPupil, "position", pupilTarget, duration);
		_stateTransition.TweenProperty(_rightPupil, "position", pupilTarget, duration);
		_stateTransition.TweenProperty(_leaves, "scale", Vector2.One, duration);
		_stateTransition.TweenProperty(_mouth, "scale:y", mouthTarget, duration);
		_stateTransition.Chain().TweenCallback(Callable.From(() => StartStateMotion(state)));
	}

	private void ApplyDragBlend(float blend)
	{
		_dragBlend = blend;
		_pose.Position = _poseOrigin + new Vector2(0, -4 * blend);
		_pose.RotationDegrees = -9 * blend;
		_bob.SetSpeedScale(1 - blend);
		_tailWag.SetSpeedScale(Mathf.Lerp(1f, 3.6f, blend));
	}

	private void StartStateMotion(PetState state)
	{
		if (state == PetState.Thinking)
			_stateMotion = Oscillate(_leaves, "scale:x", 1, -1, 0.275, Tween.TransitionType.Linear);
		else if (state == PetState.Talking)
			_stateMotion = Oscillate(_mouth, "scale:y", 0.82f, 1.08f, 0.28);
	}

	private Tween Oscillate(Node2D target, string property, float from, float to, double halfPeriod,
		Tween.TransitionType transition = Tween.TransitionType.Sine)
	{
		var loop = CreateTween().SetLoops().SetTrans(transition).SetEase(Tween.EaseType.InOut);
		loop.TweenProperty(target, property, to, halfPeriod).From(from);
		loop.TweenProperty(target, property, from, halfPeriod);
		return loop;
	}

	private void ScheduleBlink() => _blinkTimer.Start(GD.RandRange(2.4, 6.0));

	private void Blink()
	{
		var blink = CreateTween().SetTrans(Tween.TransitionType.Sine).SetEase(Tween.EaseType.InOut);
		blink.TweenProperty(_leftEye, "scale:y", 0.08f, 0.1);
		blink.Parallel().TweenProperty(_rightEye, "scale:y", 0.08f, 0.1);
		blink.TweenProperty(_leftEye, "scale:y", 1.0f, 0.1);
		blink.Parallel().TweenProperty(_rightEye, "scale:y", 1.0f, 0.1);
		ScheduleBlink();
	}
}
