using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using global::Godot;
using MaiBot.Connection.DesktopPet;
using MaiBot.Connection.Host;
using MaiBot.Godot.Desktop;

namespace MaiBot.Godot.UI;

public partial class PetChat : PanelContainer
{
	private const string Preferences = "user://connection.cfg";
	private const string SavedSession = "protected_session";
	private const int HistoryLimit = 160;
	private readonly ConcurrentQueue<Action> _updates = new();
	private readonly CancellationTokenSource _lifetime = new();
	private readonly ConfigFile _preferences = new();
	private readonly List<ChatMessage> _messages = new();
	private readonly Dictionary<ChatMessage, MessageBubble> _messageBubbles = new(ReferenceEqualityComparer.Instance);
	private readonly Dictionary<string, string> _drafts = new();
	private int _renderIndex = -1;
	private HashSet<ChatMessage>? _historyBaseline;
	private IReadOnlyList<BotInstance> _bots = Array.Empty<BotInstance>();
	private MaiBotHostClient? _host;
	private DesktopPetConnection? _connection;
	private CancellationTokenSource? _session;
	private string _clientId = "";
	private string _conversation = "";
	private string? _screenReadTarget;
	private bool _restartForScreenPermission;
	private bool _remoteScreenEnabled;
	private bool _readingScreen;
	private bool _ready;
	private bool _signedIn;
	private bool _sending;
	private bool _loggingIn;
	private Tween? _speech;

	private Control _conversationPage = null!;
	private Control _settingsPage = null!;
	private LineEdit _address = null!;
	private LineEdit _password = null!;
	private CheckBox _rememberLogin = null!;
	private OptionButton _botPicker = null!;
	private Button _login = null!;
	private Button _connect = null!;
	private CheckButton _screenRead = null!;
	private Button _readScreen = null!;
	private IScreenCapture _screenCapture = null!;
	private Button _send = null!;
	private LineEdit _composer = null!;
	private Label _status = null!;
	private Label _error = null!;
	private Label _empty = null!;
	private Label _activity = null!;
	private ScrollContainer _scroll = null!;
	private VBoxContainer _log = null!;

	private sealed record ChatMessage(string Id, string Text, bool Mine);
	private sealed record MessageBubble(HBoxContainer Row, Label Label, float Width);

	public event Action<bool, bool>? ConversationChanged;
	public event Action<string>? PreviewChanged;
	public event Action? PageChanged;

	public bool SettingsVisible => _settingsPage.Visible;

	public override void _Ready()
	{
		_conversationPage = GetNode<Control>("%Conversation");
		_settingsPage = GetNode<Control>("%ConnectionSettings");
		_address = GetNode<LineEdit>("%Address");
		_password = GetNode<LineEdit>("%Password");
		_rememberLogin = GetNode<CheckBox>("%RememberLogin");
		_botPicker = GetNode<OptionButton>("%BotPicker");
		_login = GetNode<Button>("%Login");
		_connect = GetNode<Button>("%Connect");
		_screenRead = GetNode<CheckButton>("%ScreenRead");
		_readScreen = GetNode<Button>("%ReadScreen");
		_screenCapture = new GodotScreenCapture(_updates.Enqueue);
		_send = GetNode<Button>("%Send");
		_composer = GetNode<LineEdit>("%Composer");
		_status = GetNode<Label>("%ConnectionStatus");
		_error = GetNode<Label>("%Feedback");
		_empty = GetNode<Label>("%EmptyChat");
		_activity = GetNode<Label>("%Activity");
		_scroll = GetNode<ScrollContainer>("%HistoryScroll");
		_log = GetNode<VBoxContainer>("%MessageLog");

		_preferences.Load(Preferences);
		_address.Text = _preferences.GetValue("host", "address", "http://127.0.0.1:8001").AsString();
		_clientId = _preferences.GetValue("host", "client_id", "").AsString();
		if (!Guid.TryParseExact(_clientId, "N", out _))
			_clientId = Guid.NewGuid().ToString("N");

		_rememberLogin.Visible = OperatingSystem.IsWindows();
		_rememberLogin.SetPressedNoSignal(_rememberLogin.Visible &&
			_preferences.GetValue("host", "remember_login", true).AsBool());
		_rememberLogin.Toggled += SetRememberLogin;
		_login.Pressed += () => Login();
		_password.TextSubmitted += _ => Login();
		_connect.Pressed += ConnectOrDisconnect;
		_screenRead.Toggled += SetScreenReadPermission;
		_readScreen.Pressed += ReadScreen;
		_botPicker.ItemSelected += _ => UpdateControls();
		_address.TextChanged += _ => UpdateControls();
		_send.Pressed += SendMessage;
		_composer.TextSubmitted += _ => SendMessage();
		_composer.TextChanged += _ => UpdateControls();
		GetNode<Button>("%SetupShortcut").Pressed += ShowSettings;
		GetNode<Button>("%BackToChat").Pressed += ShowConversation;
		GetNode<Button>("%CollapseChat").Pressed += Hide;
		GetViewport().SizeChanged += ResizeMessageBubbles;
		UpdateControls();
		if (_rememberLogin.ButtonPressed && _preferences.HasSectionKey("host", SavedSession))
			Login(restoreSession: true);
	}

	public override void _Process(double delta)
	{
		while (_updates.TryDequeue(out var update))
			update();
		if (_renderIndex >= 0)
			RenderBubbleBatch();
	}

	public override void _ExitTree()
	{
		GetViewport().SizeChanged -= ResizeMessageBubbles;
		_lifetime.Cancel();
		_session?.Cancel();
		_speech?.Kill();
		_host?.Dispose();
	}

	public void ShowSettings()
	{
		Show();
		_conversationPage.Hide();
		_settingsPage.Show();
		_error.Hide();
		PageChanged?.Invoke();
	}

	public void ShowConversation()
	{
		Show();
		_settingsPage.Hide();
		_conversationPage.Show();
		_error.Hide();
		PageChanged?.Invoke();
		if (_ready)
			_composer.GrabFocus();
	}

	public async void NotifyClick()
	{
		if (!_ready || _connection is null || _session is null)
			return;
		try
		{
			await _connection.NotifyClickAsync(_session.Token);
		}
		catch (Exception exception) when (IsConnectionFailure(exception))
		{
			// A click is transient; the connection loop handles a broken socket.
		}
	}

	private async void Login(bool restoreSession = false)
	{
		if (_loggingIn || _session is not null)
			return;
		_loggingIn = true;
		_signedIn = false;
		_bots = Array.Empty<BotInstance>();
		_botPicker.Clear();
		UpdateControls();
		_error.Hide();
		var password = _password.Text;
		_password.Clear();

		try
		{
			var address = _address.Text.Trim();
			if (_host is null || _host.Address.AbsoluteUri.TrimEnd('/') != address.TrimEnd('/'))
			{
				_host?.Dispose();
				_host = null;
				_host = new MaiBotHostClient(address);
			}
			_address.Text = _host.Address.AbsoluteUri.TrimEnd('/');
			if (restoreSession && OperatingSystem.IsWindows())
			{
				var encrypted = _preferences.GetValue("host", SavedSession, "").AsString();
				if (WindowsSessionCache.Unprotect(encrypted, _host.Address) is not { } session ||
					!_host.TryRestoreSessionCookie(session))
					throw new UnauthorizedAccessException("WebUI 会话已失效，请重新输入密码");
			}
			_bots = await _host.LoginAsync(password, _lifetime.Token);
			if (_lifetime.IsCancellationRequested)
				return;
			_signedIn = true;
			_password.PlaceholderText = "输入密码";
			_status.Text = "已登录";
			_status.TooltipText = "";
			var selected = -1;
			var previous = _preferences.GetValue("host", "bot", "").AsString();
			for (var index = 0; index < _bots.Count; index++)
			{
				var bot = _bots[index];
				var running = bot.Status == "running";
				_botPicker.AddItem(running ? bot.Name : $"{bot.Name}（未运行）");
				_botPicker.SetItemDisabled(index, !running);
				if (running && (selected < 0 || bot.Id == previous))
					selected = index;
			}
			_botPicker.Select(selected);
			if (selected < 0)
				ShowError("没有可连接的 Bot，请在 MaiBot 宿主中启动 Bot");
			_preferences.SetValue("host", "address", _address.Text);
			_preferences.SetValue("host", "client_id", _clientId);
			SaveLoginPreferences();
		}
		catch (UnauthorizedAccessException) when (restoreSession && !_lifetime.IsCancellationRequested)
		{
			_password.PlaceholderText = "请重新输入密码";
			UpdateStatus(PetConnectionState.LoginRequired, "WebUI 会话已失效，请重新输入密码", showFeedback: false);
		}
		catch (Exception exception) when (IsConnectionFailure(exception) || exception is ArgumentException)
		{
			if (_lifetime.IsCancellationRequested)
				return;
			if (restoreSession)
			{
				_status.Text = "未恢复登录";
				_status.TooltipText = DisplayError(exception);
			}
			else
			{
				ShowError(DisplayError(exception));
			}
		}
		finally
		{
			_loggingIn = false;
			if (!_lifetime.IsCancellationRequested)
				UpdateControls();
		}
	}

	private void SetRememberLogin(bool enabled)
	{
		_preferences.SetValue("host", "remember_login", enabled);
		SaveLoginPreferences();
	}

	private void SaveLoginPreferences()
	{
		if (_preferences.HasSectionKey("host", SavedSession))
			_preferences.EraseSectionKey("host", SavedSession);
		if (OperatingSystem.IsWindows() && _signedIn && _rememberLogin.ButtonPressed && _host is { } host &&
			_preferences.GetValue("host", "address", "").AsString() == host.Address.AbsoluteUri.TrimEnd('/') &&
			host.GetSessionCookie() is { } session)
		{
			try
			{
				_preferences.SetValue("host", SavedSession, WindowsSessionCache.Protect(session, host.Address));
			}
			catch (CryptographicException)
			{
				ShowError("Windows 无法保存登录会话，本次仍可继续连接");
			}
		}
		if (_preferences.Save(Preferences) != Error.Ok)
			ShowError("无法保存本地登录设置");
	}

	private void ForgetSavedSession()
	{
		if (!_preferences.HasSectionKey("host", SavedSession))
			return;
		_preferences.EraseSectionKey("host", SavedSession);
		if (_preferences.Save(Preferences) != Error.Ok)
			ShowError("无法清除本地登录会话");
	}

	private void ConnectOrDisconnect()
	{
		if (_session is not null)
		{
			_restartForScreenPermission = false;
			_session.Cancel();
			UpdateStatus(PetConnectionState.Connecting, "正在断开");
		}
		else
		{
			StartConnection();
		}
	}

	private void StartConnection(bool refreshScreenPermission = false)
	{
		if (_host is null || !HasSelectedBot())
			return;

		var bot = _bots[_botPicker.Selected];
		var key = _host.Address.AbsoluteUri + bot.Id;
		var screenReadAllowed = _screenCapture.IsSupported && _screenReadTarget == key;
		if (_conversation != key)
		{
			if (_conversation.Length > 0 && _composer.Text.Length > 0)
				_drafts[_conversation] = _composer.Text;
			_composer.Text = _drafts.Remove(key, out var draft) ? draft : "";
			_conversation = key;
			_historyBaseline = null;
			_messages.Clear();
			RenderHistory();
			PreviewChanged?.Invoke("");
		}
		_preferences.SetValue("host", "bot", bot.Id);
		_preferences.Save(Preferences);
		_connection = new DesktopPetConnection(_host, bot, _clientId);
		_session = CancellationTokenSource.CreateLinkedTokenSource(_lifetime.Token);
		if (!refreshScreenPermission)
			ShowConversation();
		UpdateControls();
		ObserveConnection(_connection, _session, screenReadAllowed, refreshScreenPermission);
	}

	private void SetScreenReadPermission(bool allowed)
	{
		var target = ScreenReadTarget();
		if (target is null || !_screenCapture.IsSupported)
			return;

		_screenReadTarget = allowed ? target : null;
		if (_session is not null)
		{
			_restartForScreenPermission = true;
			_session.Cancel();
			UpdateStatus(PetConnectionState.Connecting, "正在更新读屏权限");
		}
		else
		{
			UpdateControls();
		}
	}

	private async void ReadScreen()
	{
		if (_readScreen.Disabled || _connection is null || _session is null)
			return;

		var session = _session;
		_readingScreen = true;
		_error.Hide();
		UpdateControls();
		try
		{
			await _connection.RequestScreenReadAsync(session.Token);
		}
		catch (Exception exception) when (IsConnectionFailure(exception))
		{
			if (session == _session && !session.IsCancellationRequested)
			{
				_readingScreen = false;
				ShowError(DisplayError(exception));
				UpdateControls();
			}
		}
	}

	private async void ObserveConnection(DesktopPetConnection connection, CancellationTokenSource session,
		bool screenReadAllowed, bool refreshScreenPermission)
	{
		try
		{
			await connection.RunAsync((state, detail) => _updates.Enqueue(() =>
			{
				if (!session.IsCancellationRequested && _session == session)
					UpdateStatus(state, detail);
			}), (message, token) => DispatchAsync(message, screenReadAllowed, token), session.Token,
				screenReadAllowed, refreshScreenPermission);
		}
		catch (Exception exception) when (IsConnectionFailure(exception))
		{
			if (!_lifetime.IsCancellationRequested)
				ShowError(DisplayError(exception));
		}
		finally
		{
			if (_lifetime.IsCancellationRequested)
				session.Dispose();
			else
				_updates.Enqueue(() => FinishConnection(session));
		}
	}

	private void FinishConnection(CancellationTokenSource session)
	{
		if (_session == session)
		{
			_session = null;
			_connection = null;
			_ready = false;
			_remoteScreenEnabled = false;
			_readingScreen = false;
			ClearActivity();
			if (session.IsCancellationRequested)
				_status.Text = "未连接";
			if (_restartForScreenPermission)
			{
				_restartForScreenPermission = false;
				StartConnection(refreshScreenPermission: true);
			}
			UpdateControls();
		}
		session.Dispose();
	}

	private void UpdateStatus(PetConnectionState state, string detail, bool showFeedback = true)
	{
		if (state == PetConnectionState.LoginRequired)
		{
			_signedIn = false;
			ForgetSavedSession();
		}
		_ready = state == PetConnectionState.Ready;
		_status.Text = state switch
		{
			PetConnectionState.Ready => "已连接",
			PetConnectionState.Connecting => detail == "正在连接 MaiBot" ? "连接中" : detail,
			PetConnectionState.Reconnecting => "重连中",
			PetConnectionState.LoginRequired => "需登录",
			_ => "连接失败"
		};
		_status.TooltipText = detail;
		if (_ready)
		{
			_error.Hide();
			RefreshHistory();
		}
		else
		{
			_remoteScreenEnabled = false;
			_readingScreen = false;
			ClearActivity();
			if (showFeedback && state != PetConnectionState.Connecting)
				ShowError(detail);
		}
		UpdateControls();
	}

	private async void RefreshHistory()
	{
		if (_connection is null || _session is null)
			return;
		try
		{
			_historyBaseline = new HashSet<ChatMessage>(_messages, ReferenceEqualityComparer.Instance);
			await _connection.RequestHistoryAsync(_session.Token);
		}
		catch (Exception exception) when (IsConnectionFailure(exception))
		{
			if (_ready && !_lifetime.IsCancellationRequested)
				ShowError("聊天记录同步失败");
		}
	}

	private async void SendMessage()
	{
		var text = _composer.Text.Trim();
		if (text.Length == 0 || !_ready || _sending || _connection is null || _session is null)
			return;
		if (text.Length > DesktopPetConnection.MaxChatLength)
		{
			ShowError($"消息过长，请缩短后再发送（上限 {DesktopPetConnection.MaxChatLength}，部分表情占两位）");
			return;
		}
		var session = _session;
		var connection = _connection;
		var conversation = _conversation;
		var pending = new ChatMessage("", text + "（发送中…）", true);
		_sending = true;
		_error.Hide();

		try
		{
			_messages.Add(pending);
			RenderHistory();
			UpdateControls();
			var receipt = await connection.SendChatAsync(text, session.Token);
			if (_lifetime.IsCancellationRequested)
				return;
			if (_conversation != conversation)
			{
				_drafts.Remove(conversation);
				return;
			}
			_composer.Clear();
			var index = _messages.IndexOf(pending);
			if (index >= 0 && !_messages.Any(message => message.Id == receipt.MessageId))
				_messages[index] = new ChatMessage(receipt.MessageId, text, true);
		}
		catch (Exception exception) when (IsConnectionFailure(exception))
		{
			if (!_lifetime.IsCancellationRequested && _conversation == conversation)
			{
				ShowError($"发送未确认：{DisplayError(exception)}");
			}
		}
		finally
		{
			_sending = false;
			if (!_lifetime.IsCancellationRequested)
			{
				_messages.Remove(pending);
				RenderHistory();
				UpdateControls();
			}
		}
	}

	private Task<DesktopPetCommandResult> DispatchAsync(JsonElement message, bool screenReadAllowed,
		CancellationToken cancellationToken)
	{
		var type = ReadText(message, "type");
		switch (type)
		{
			case "capture_screen":
				return CaptureScreenAsync(screenReadAllowed, cancellationToken);
			case "applications":
				return ReadApplicationsAsync(cancellationToken);
		}

		// Decode large payloads on the connection loop, before entering the scene tree.
		string? reply = null;
		List<ChatMessage>? history = null;
		try
		{
			if (type is "reply" or "notice")
				reply = ReadParts(message);
			else if (type == "history" && message.TryGetProperty("items", out var items) &&
				items.ValueKind == JsonValueKind.Array)
				history = ReadHistory(items);
		}
		catch (Exception exception) when (exception is InvalidOperationException or JsonException)
		{
			return Task.FromResult(new DesktopPetCommandResult(Error: "无法解析桌宠消息"));
		}

		var acknowledgement = new TaskCompletionSource<DesktopPetCommandResult>(
			TaskCreationOptions.RunContinuationsAsynchronously);
		_updates.Enqueue(() =>
		{
			if (cancellationToken.IsCancellationRequested)
			{
				acknowledgement.TrySetCanceled(cancellationToken);
				return;
			}
			try
			{
				acknowledgement.TrySetResult(new DesktopPetCommandResult(Error: HandleCommand(message, reply, history)));
			}
			catch (Exception exception)
			{
				acknowledgement.TrySetResult(new DesktopPetCommandResult(Error: "Godot 桌宠处理指令失败：" + exception.Message));
			}
		});
		return acknowledgement.Task;
	}

	private async Task<DesktopPetCommandResult> CaptureScreenAsync(bool allowed, CancellationToken cancellationToken)
	{
		if (!allowed)
			return new(Error: "请在 Godot 桌宠设置中允许读取主屏");

		try
		{
			var shot = await _screenCapture.CaptureAsync(cancellationToken).ConfigureAwait(false);
			return DesktopPetCommandResult.ScreenCapture(shot.Png, shot.CapturedAt);
		}
		catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested)
		{
			throw;
		}
		catch (Exception exception)
		{
			return new(Error: "截屏失败：" + exception.Message);
		}
	}

	private static async Task<DesktopPetCommandResult> ReadApplicationsAsync(CancellationToken cancellationToken)
	{
		try
		{
			var items = await Task.Run(() => RunningApplications.Read(cancellationToken), cancellationToken)
				.ConfigureAwait(false);
			return DesktopPetCommandResult.Applications(items);
		}
		catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested)
		{
			throw;
		}
		catch (Exception exception)
		{
			return new(Error: "读取运行中的应用失败：" + exception.Message);
		}
	}

	private string? HandleCommand(JsonElement message, string? reply, List<ChatMessage>? history)
	{
		switch (ReadText(message, "type"))
		{
			case "thinking":
				_speech?.Kill();
				_activity.Text = "麦麦正在思考";
				_activity.Show();
				ConversationChanged?.Invoke(true, false);
				break;
			case "thinking_caption":
				var caption = ReadText(message, "text");
				_activity.Text = caption;
				_activity.Visible = caption.Length > 0;
				break;
			case "idle":
				ClearActivity();
				break;
			case "reply":
			case "notice":
				var text = reply ?? "";
				if (text.Length == 0)
					return "消息中没有可显示的内容";
				var id = ReadText(message, "message_id");
				if (id.Length == 0 || !_messages.Any(row => row.Id == id))
					_messages.Add(new ChatMessage(id, text, false));
				PreviewChanged?.Invoke(text);
				_activity.Hide();
				_speech?.Kill();
				ConversationChanged?.Invoke(false, true);
				_speech = CreateTween();
				_speech.TweenInterval(Math.Clamp(text.Length * 0.06, 1.2, 5));
				_speech.TweenCallback(Callable.From(() => ConversationChanged?.Invoke(false, false)));
				RenderHistory();
				break;
			case "history":
				var historyError = ReadText(message, "error");
				if (historyError.Length > 0)
					ShowError(historyError);
				else if (history is not null)
					MergeHistory(history);
				break;
			case "show":
				GetWindow().Show();
				break;
			case "screen_state":
				_remoteScreenEnabled = IsTrue(message, "enabled");
				_readingScreen = IsTrue(message, "busy") || IsTrue(message, "reading");
				var screenError = ReadText(message, "error");
				if (_screenRead.ButtonPressed && screenError.Length > 0)
					ShowError(screenError);
				UpdateControls();
				break;
			case "skin":
			case "exploration_state":
			case "buttons":
				break;
			default:
				return "这个 Godot 客户端当前不支持此指令";
		}
		return null;
	}

	private static List<ChatMessage> ReadHistory(JsonElement items)
	{
		var history = new List<ChatMessage>();
		var seen = new HashSet<string>();
		foreach (var item in items.EnumerateArray().TakeLast(HistoryLimit))
		{
			var id = ReadText(item, "id");
			if (id.Length == 0 || seen.Contains(id))
				continue;
			var text = ReadParts(item);
			if (text.Length > 0 && seen.Add(id))
				history.Add(new ChatMessage(id, text, ReadText(item, "who") == "me"));
		}
		return history;
	}

	private void MergeHistory(List<ChatMessage> history)
	{
		// Preserve gaps in a lagging snapshot: local A,B,C + remote A,C must keep B before C.
		var seen = history.Select(row => row.Id).ToHashSet();
		var firstShared = _messages.FindIndex(row => seen.Contains(row.Id));
		var insertAt = history.Count;
		for (var i = _messages.Count - 1; i >= 0; i--)
		{
			var row = _messages[i];
			if (seen.Contains(row.Id))
			{
				insertAt = history.FindIndex(item => item.Id == row.Id);
				if (history[insertAt] == row)
					history[insertAt] = row;
				continue;
			}
			var isOldPrefix = (firstShared < 0 || i < firstShared) &&
				(_historyBaseline?.Contains(row) ?? true) && !(row.Mine && row.Id.Length == 0);
			history.Insert(isOldPrefix ? 0 : insertAt, row);
		}
		_messages.Clear();
		_messages.AddRange(history);
		_historyBaseline = null;
		RenderHistory();
	}

	private void RenderHistory()
	{
		var limit = HistoryLimit + (_messages.Any(row => row.Mine && row.Id.Length == 0) ? 1 : 0);
		if (_messages.Count > limit)
			_messages.RemoveRange(0, _messages.Count - limit);
		var visible = new HashSet<ChatMessage>(_messages, ReferenceEqualityComparer.Instance);
		foreach (var (message, existing) in _messageBubbles)
		{
			if (visible.Contains(message))
				continue;
			_log.RemoveChild(existing.Row);
			existing.Row.QueueFree();
			_messageBubbles.Remove(message);
		}
		_empty.Visible = _messages.Count == 0;
		_scroll.Visible = _messages.Count > 0;
		_renderIndex = 0;
	}

	private void RenderBubbleBatch()
	{
		// Bound both the number of scene nodes and text shaping work per frame.
		var rowsLeft = 16;
		var charactersLeft = 12000;
		while (_renderIndex < _messages.Count && rowsLeft > 0 && charactersLeft > 0)
		{
			var index = _renderIndex++;
			var message = _messages[index];
			if (_messageBubbles.TryGetValue(message, out var existing))
			{
				if (existing.Row.GetIndex() != index)
					_log.MoveChild(existing.Row, index);
				continue;
			}
			rowsLeft--;
			charactersLeft -= message.Text.Length;
			var row = new HBoxContainer
			{
				Alignment = message.Mine ? BoxContainer.AlignmentMode.End : BoxContainer.AlignmentMode.Begin
			};
			var bubble = new PanelContainer();
			bubble.AddThemeStyleboxOverride("panel", PetPalette.Box(message.Mine ? "#f5dcc1" : "#f7ede0", "#d7bfa5", 14, 12, 8));
			var label = new Label { Text = message.Text, AutowrapMode = TextServer.AutowrapMode.WordSmart };
			var fontSize = GetThemeDefaultFontSize();
			var font = GetThemeDefaultFont();
			var width = message.Text.Length > 512 ? 540 :
				font.GetMultilineStringSize(message.Text, fontSize: fontSize).X;
			_messageBubbles.Add(message, new MessageBubble(row, label, width + 2));
			bubble.AddChild(label);
			row.AddChild(bubble);
			_log.AddChild(row);
			if (row.GetIndex() != index)
				_log.MoveChild(row, index);
		}
		ResizeMessageBubbles();
		if (_renderIndex == _messages.Count)
			_renderIndex = -1;
		_scroll.SetDeferred(ScrollContainer.PropertyName.ScrollVertical, int.MaxValue);
	}

	private void ResizeMessageBubbles()
	{
		var maxWidth = Math.Clamp((GetViewportRect().Size.X - 500) * 0.7f + 305, 305, 540);
		foreach (var (_, label, width) in _messageBubbles.Values)
			label.CustomMinimumSize = new Vector2(Math.Clamp(width, 29, maxWidth), 0);
	}

	private void ClearActivity()
	{
		_speech?.Kill();
		_activity.Hide();
		ConversationChanged?.Invoke(false, false);
	}

	private bool HasSelectedBot() =>
		_host is not null && _address.Text.Trim().TrimEnd('/') == _host.Address.AbsoluteUri.TrimEnd('/') &&
		_botPicker.Selected >= 0 && _botPicker.Selected < _bots.Count && _bots[_botPicker.Selected].Status == "running";

	private string? ScreenReadTarget() =>
		HasSelectedBot() ? _host!.Address.AbsoluteUri + _bots[_botPicker.Selected].Id : null;

	private void UpdateControls()
	{
		_address.Editable = !_loggingIn && _session is null;
		_password.Editable = _address.Editable;
		_login.Disabled = !_address.Editable;
		_rememberLogin.Disabled = _loggingIn;
		_login.Text = _loggingIn ? "登录中…" : "登录";
		_botPicker.Disabled = _bots.Count == 0 || _loggingIn || _session is not null;
		_connect.Disabled = _session is null && !HasSelectedBot();
		_connect.Text = _session is null ? "连接" : "断开";
		var target = ScreenReadTarget();
		_screenRead.Disabled = !_screenCapture.IsSupported || target is null || _loggingIn;
		_screenRead.SetPressedNoSignal(!_screenRead.Disabled && _screenReadTarget == target);
		_readScreen.Disabled = !_ready || !_screenRead.ButtonPressed || !_remoteScreenEnabled || _readingScreen;
		_readScreen.TooltipText = _ready && _screenRead.ButtonPressed && !_remoteScreenEnabled
			? "请在 MaiBot WebUI 的桌宠设置中开启「允许读取桌面」。"
			: "截取一次主屏并发给麦麦。";
		_composer.Editable = _ready && !_sending;
		_send.Disabled = !_ready || _sending || string.IsNullOrWhiteSpace(_composer.Text);
		_send.Text = _sending ? "发送中" : "发送";
		_empty.Text = _ready ? "发一条消息，和麦麦聊聊。" : "连接 MaiBot 后即可聊天。";
	}

	private void ShowError(string message)
	{
		_error.Text = message.Length > 220 ? message[..220] + "…" : message;
		_error.TooltipText = message;
		_error.Show();
	}

	private static string ReadParts(JsonElement message)
	{
		if (!message.TryGetProperty("parts", out var parts) || parts.ValueKind != JsonValueKind.Array)
			return "";
		const int maxLines = 100;
		var lines = 1;
		var result = new StringBuilder();
		foreach (var part in parts.EnumerateArray())
		{
			var text = ReadText(part, "kind") switch
			{
				"text" => ReadText(part, "text"),
				"image" => "[图片]",
				_ => ""
			};
			var length = 0;
			foreach (var rune in text.EnumerateRunes())
			{
				if (result.Length + length + rune.Utf16SequenceLength > DesktopPetConnection.MaxChatLength ||
					(rune.Value == '\n' && ++lines > maxLines))
					return result.Append(text, 0, length).Append("…（内容过长，已截断）").ToString();
				length += rune.Utf16SequenceLength;
			}
			result.Append(text);
		}
		return result.ToString();
	}

	private static bool IsTrue(JsonElement node, string key) =>
		node.TryGetProperty(key, out var value) && value.ValueKind == JsonValueKind.True;

	private static string ReadText(JsonElement node, string key) =>
		node.ValueKind == JsonValueKind.Object && node.TryGetProperty(key, out var value) &&
		value.ValueKind == JsonValueKind.String ? value.GetString() ?? "" : "";

	private static bool IsConnectionFailure(Exception exception) => exception is HttpRequestException or
		System.Net.WebSockets.WebSocketException or UnauthorizedAccessException or OperationCanceledException or
		IOException or InvalidDataException or JsonException or InvalidOperationException;

	private static string DisplayError(Exception exception) => exception is OperationCanceledException
		? "请求超时或连接已断开"
		: exception.Message;
}
