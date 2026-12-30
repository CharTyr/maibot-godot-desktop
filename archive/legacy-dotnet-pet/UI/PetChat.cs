using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Diagnostics;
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
	private const int MaxMessages = 160;
	private const int MaxMessageRunes = 10_000;
	private const int MaxDisplayMessageChars = 16_000;
	private static readonly TimeSpan ScreenReadWatchdogTimeout = TimeSpan.FromSeconds(30);

	private readonly ConcurrentQueue<Action> _updates = new();
	private readonly CancellationTokenSource _lifetime = new();
	private readonly ConfigFile _preferences = new();
	private readonly List<ChatMessage> _messages = new();
	private readonly List<RenderedMessage> _renderedMessages = new();
	private IReadOnlyList<BotInstance> _bots = Array.Empty<BotInstance>();
	private MaiBotHostClient? _host;
	private DesktopPetConnection? _connection;
	private CancellationTokenSource? _session;
	private ChatMessage? _pendingDraft;
	private HashSet<ChatMessage>? _historyBaseline;
	private readonly Dictionary<string, string> _drafts = new();
	private StyleBoxFlat _mineBubbleStyle = null!;
	private StyleBoxFlat _otherBubbleStyle = null!;
	private string _clientId = "";
	private string _conversation = "";
	private string? _screenReadTarget;
	private long _screenReadStartedAt;
	private int _activeUiTasks;
	private int _lifetimeDisposed;
	private volatile bool _exited;
	private bool _disconnecting;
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
	private sealed record RenderedMessage(HBoxContainer Row, Label Label, float Width);

	public event Action<bool, bool>? ConversationChanged;
	public event Action<string>? PreviewChanged;
	public event Action? PageChanged;

	public bool SettingsVisible => _settingsPage.Visible;

	private bool IsShuttingDown => _exited ||
		(Volatile.Read(ref _lifetimeDisposed) == 0 && _lifetime.IsCancellationRequested);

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
		_mineBubbleStyle = PetPalette.Box("#f5dcc1", "#d7bfa5", 14, 12, 8);
		_otherBubbleStyle = PetPalette.Box("#f7ede0", "#d7bfa5", 14, 12, 8);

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

		if (_readingScreen && _screenReadStartedAt != 0 &&
			Stopwatch.GetElapsedTime(_screenReadStartedAt) >= ScreenReadWatchdogTimeout)
		{
			SetReadingScreen(false);
			ShowError("读屏响应超时，请稍后重试");
			UpdateControls();
		}
	}

	public override void _ExitTree()
	{
		_exited = true;
		GetViewport().SizeChanged -= ResizeMessageBubbles;
		_speech?.Kill();
		try
		{
			_lifetime.Cancel();
		}
		catch (ObjectDisposedException)
		{
		}
		try
		{
			_session?.Cancel();
		}
		catch (ObjectDisposedException)
		{
		}
		_host?.Dispose();
		if (Volatile.Read(ref _activeUiTasks) == 0)
			TryDisposeLifetime();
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

	public void NotifyClick() => RunUiTask(NotifyClickAsync, showError: false);

	private async void RunUiTask(Func<Task> action, bool showError = true)
	{
		if (_exited)
			return;
		Interlocked.Increment(ref _activeUiTasks);
		try
		{
			await action();
		}
		catch (OperationCanceledException) when (IsShuttingDown)
		{
			// Shutting down.
		}
		catch (Exception exception)
		{
			GD.PushError($"[PetChat] {exception}");
			if (showError && !IsShuttingDown && IsInsideTree())
			{
				ShowError(DisplayError(exception));
				UpdateControls();
			}
		}
		finally
		{
			if (Interlocked.Decrement(ref _activeUiTasks) == 0 && _exited)
				TryDisposeLifetime();
		}
	}

	private void TryDisposeLifetime()
	{
		if (Interlocked.Exchange(ref _lifetimeDisposed, 1) == 0)
			_lifetime.Dispose();
	}

	private async Task NotifyClickAsync()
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

	private void Login(bool restoreSession = false) => RunUiTask(() => LoginAsync(restoreSession));

	private async Task LoginAsync(bool restoreSession = false)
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
			if (IsShuttingDown)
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
		catch (UnauthorizedAccessException) when (restoreSession && !IsShuttingDown)
		{
			_password.PlaceholderText = "请重新输入密码";
			UpdateStatus(PetConnectionState.LoginRequired, "WebUI 会话已失效，请重新输入密码", showFeedback: false);
		}
		catch (Exception exception) when (IsConnectionFailure(exception) || exception is ArgumentException)
		{
			if (IsShuttingDown)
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
			if (!IsShuttingDown)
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
			if (_disconnecting)
				return;
			_disconnecting = true;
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
			_composer.Text = _drafts.Remove(key, out var saved) ? saved : "";
			_conversation = key;
			_historyBaseline = null;
			ClearMessages();
			PreviewChanged?.Invoke("");
		}
		_preferences.SetValue("host", "bot", bot.Id);
		_preferences.Save(Preferences);
		_disconnecting = false;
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
		if (_session is not null && !_disconnecting && !_session.IsCancellationRequested)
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

	private void ReadScreen() => RunUiTask(ReadScreenAsync);

	private async Task ReadScreenAsync()
	{
		if (_readScreen.Disabled || _connection is null || _session is null)
			return;

		var session = _session;
		SetReadingScreen(true);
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
				SetReadingScreen(false);
				ShowError(DisplayError(exception));
				UpdateControls();
			}
		}
	}

	private void ObserveConnection(DesktopPetConnection connection, CancellationTokenSource session,
		bool screenReadAllowed, bool refreshScreenPermission) =>
		RunUiTask(() => ObserveConnectionAsync(connection, session, screenReadAllowed, refreshScreenPermission));

	private async Task ObserveConnectionAsync(DesktopPetConnection connection, CancellationTokenSource session,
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
			if (!IsShuttingDown)
				ShowError(DisplayError(exception));
		}
		finally
		{
			if (IsShuttingDown)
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
			_disconnecting = false;
			_ready = false;
			_remoteScreenEnabled = false;
			SetReadingScreen(false);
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
			SetReadingScreen(false);
			ClearActivity();
			if (showFeedback && state != PetConnectionState.Connecting)
				ShowError(detail);
		}
		UpdateControls();
	}

	private void RefreshHistory() => RunUiTask(RefreshHistoryAsync);

	private async Task RefreshHistoryAsync()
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
			if (_ready && !IsShuttingDown)
				ShowError("聊天记录同步失败");
		}
	}

	private void SendMessage() => RunUiTask(SendMessageAsync);

	private async Task SendMessageAsync()
	{
		var text = _composer.Text.Trim();
		if (text.Length == 0 || !_ready || _sending || _connection is null || _session is null)
			return;
		if (CountRunes(text) > MaxMessageRunes)
		{
			ShowError($"请输入 1 至 {MaxMessageRunes} 字的消息");
			return;
		}
		var session = _session;
		var connection = _connection;
		var conversation = _conversation;
		var pending = new ChatMessage("", text + "（发送中…）", true);
		_sending = true;
		_pendingDraft = draft;
		_error.Hide();
		AppendMessage(draft);
		UpdateControls();

		try
		{
			_messages.Add(pending);
			RenderHistory();
			UpdateControls();
			var receipt = await connection.SendChatAsync(text, session.Token);
			if (IsShuttingDown)
				return;
			if (_conversation != conversation)
			{
				_drafts.Remove(conversation);
				return;
			}
			_composer.Clear();
			var index = _messages.IndexOf(draft);
			if (index >= 0)
			{
				if (_messages.Any(message => message.Id == receipt.MessageId))
					RemoveMessageAt(index);
				else
					_messages[index] = draft with { Id = receipt.MessageId };
			}
			_composer.Clear();
			var index = _messages.IndexOf(pending);
			if (index >= 0 && !_messages.Any(message => message.Id == receipt.MessageId))
				_messages[index] = new ChatMessage(receipt.MessageId, text, true);
		}
		catch (Exception exception) when (IsConnectionFailure(exception) || exception is ArgumentException)
		{
			if (!IsShuttingDown && _conversation == conversation)
			{
				var index = _messages.IndexOf(draft);
				if (index >= 0)
					RemoveMessageAt(index);
				ShowError($"发送未确认：{DisplayError(exception)}");
			}
		}
		finally
		{
			if (ReferenceEquals(_pendingDraft, draft))
				_pendingDraft = null;
			_sending = false;
			if (!IsShuttingDown)
			{
				while (_messages.Count > HistoryLimit)
					RemoveMessageAt(0);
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

		// Clone only UI commands handed across to the main-thread queue so JsonDocument can be disposed safely.
		var ownedMessage = message.Clone();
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
				acknowledgement.TrySetResult(new DesktopPetCommandResult(Error: HandleCommand(ownedMessage)));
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
		{
			ResetReadingScreenOnError();
			return new(Error: "请在 Godot 桌宠设置中允许读取主屏");
		}

		try
		{
			var shot = await _screenCapture.CaptureAsync(cancellationToken).ConfigureAwait(false);
			return DesktopPetCommandResult.ScreenCaptureBase64Utf8(shot.Base64Utf8, shot.CapturedAt);
		}
		catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested)
		{
			throw;
		}
		catch (Exception exception)
		{
			ResetReadingScreenOnError();
			return new(Error: "截屏失败：" + exception.Message);
		}
	}

	private void ResetReadingScreenOnError()
	{
		_updates.Enqueue(() =>
		{
			if (_readingScreen && !IsShuttingDown)
			{
				SetReadingScreen(false);
				UpdateControls();
			}
		});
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
					AppendMessage(new ChatMessage(id, text, false));
				PreviewChanged?.Invoke(text);
				_activity.Hide();
				_speech?.Kill();
				ConversationChanged?.Invoke(false, true);
				_speech = CreateTween();
				_speech.TweenInterval(Math.Clamp(text.Length * 0.06, 1.2, 5));
				_speech.TweenCallback(Callable.From(() => ConversationChanged?.Invoke(false, false)));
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
				var reading = IsTrue(message, "busy") || IsTrue(message, "reading");
				SetReadingScreen(reading);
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

	private void SetReadingScreen(bool reading)
	{
		if (reading && !_readingScreen)
			_screenReadStartedAt = Stopwatch.GetTimestamp();
		else if (!reading)
			_screenReadStartedAt = 0;
		_readingScreen = reading;
	}

	private void MergeHistory(JsonElement message)
	{
		var error = ReadText(message, "error");
		if (error.Length > 0)
		{
			ShowError(error);
			return;
		}
		if (!message.TryGetProperty("items", out var items) || items.ValueKind != JsonValueKind.Array)
			return;

		var serverHistory = new List<ChatMessage>();
		var seen = new HashSet<string>(StringComparer.Ordinal);
		foreach (var item in items.EnumerateArray())
		{
			var id = ReadText(item, "id");
			if (id.Length == 0 || seen.Contains(id))
				continue;
			var text = ReadParts(item);
			if (id.Length > 0 && text.Length > 0 && seen.Add(id))
				serverHistory.Add(new ChatMessage(id, text, ReadText(item, "who") == "me"));
		}

		// Insert local gaps before their next known neighbour; live arrivals follow a disjoint snapshot.
		var merged = serverHistory;
		var firstShared = _messages.FindIndex(row => seen.Contains(row.Id));
		var insertAt = merged.Count;
		for (var i = _messages.Count - 1; i >= 0; i--)
		{
			var row = _messages[i];
			if (seen.Contains(row.Id))
			{
				insertAt = merged.FindIndex(item => item.Id == row.Id);
				continue;
			}
			var older = (firstShared < 0 || i < firstShared) &&
				(_historyBaseline?.Contains(row) ?? true) && !ReferenceEquals(row, _pendingDraft);
			merged.Insert(older ? 0 : insertAt, row);
		}
		_historyBaseline = null;

		if (merged.Count > HistoryLimit)
			merged.RemoveRange(0, merged.Count - HistoryLimit);

		if (merged.Count == _messages.Count)
		{
			var unchanged = true;
			for (var i = 0; i < merged.Count; i++)
			{
				if (merged[i] != _messages[i])
				{
					unchanged = false;
					break;
				}
			}
			if (unchanged)
				return;
		}

		_messages.Clear();
		_messages.AddRange(merged);
		RebuildHistoryView();
	}

	private void ClearMessages()
	{
		_pendingDraft = null;
		_messages.Clear();
		_renderedMessages.Clear();
		foreach (var child in _log.GetChildren())
		{
			if (visible.Contains(message))
				continue;
			_log.RemoveChild(existing.Row);
			existing.Row.QueueFree();
			_messageBubbles.Remove(message);
		}
		UpdateEmptyVisibility();
	}

	// An unacknowledged draft must not evict a confirmed message on failure.
	private int HistoryLimit => MaxMessages + (_pendingDraft is null ? 0 : 1);

	private void AppendMessage(ChatMessage message)
	{
		_messages.Add(message);
		var rendered = CreateMessageRow(message, CurrentMaxBubbleWidth());
		_renderedMessages.Add(rendered);
		_log.AddChild(rendered.Row);
		while (_messages.Count > HistoryLimit)
			RemoveMessageAt(0);
		UpdateEmptyVisibility();
		_scroll.SetDeferred(ScrollContainer.PropertyName.ScrollVertical, int.MaxValue);
	}

	private void RemoveMessageAt(int index)
	{
		_messages.RemoveAt(index);
		if (index < _renderedMessages.Count)
		{
			var row = _renderedMessages[index].Row;
			_renderedMessages.RemoveAt(index);
			_log.RemoveChild(row);
			row.QueueFree();
		}
		UpdateEmptyVisibility();
	}

	private void RebuildHistoryView()
	{
		_renderedMessages.Clear();
		foreach (var child in _log.GetChildren())
		{
			_log.RemoveChild(child);
			child.QueueFree();
		}
		if (_messages.Count > HistoryLimit)
			_messages.RemoveRange(0, _messages.Count - HistoryLimit);
		var maxWidth = CurrentMaxBubbleWidth();
		foreach (var message in _messages)
		{
			var rendered = CreateMessageRow(message, maxWidth);
			_renderedMessages.Add(rendered);
			_log.AddChild(rendered.Row);
		}
		UpdateEmptyVisibility();
		_scroll.SetDeferred(ScrollContainer.PropertyName.ScrollVertical, int.MaxValue);
	}

	private RenderedMessage CreateMessageRow(ChatMessage message, float maxWidth)
	{
		var row = new HBoxContainer
		{
			Alignment = message.Mine ? BoxContainer.AlignmentMode.End : BoxContainer.AlignmentMode.Begin
		};
		var bubble = new PanelContainer();
		bubble.AddThemeStyleboxOverride("panel", message.Mine ? _mineBubbleStyle : _otherBubbleStyle);
		var label = new Label { Text = message.Text, AutowrapMode = TextServer.AutowrapMode.WordSmart };
		var fontSize = GetThemeDefaultFontSize();
		var font = GetThemeDefaultFont();
		var maxLineWidth = 0f;
		var span = message.Text.AsSpan();
		while (true)
		{
			var newline = span.IndexOf('\n');
			var line = newline >= 0 ? span[..newline] : span;
			var lineWidth = font.GetStringSize(line.ToString(), fontSize: fontSize).X;
			if (lineWidth > maxLineWidth)
				maxLineWidth = lineWidth;
			if (newline < 0)
				break;
			span = span[(newline + 1)..];
		}
		var width = maxLineWidth + 2f;
		label.CustomMinimumSize = new Vector2(Math.Clamp(width, 29f, maxWidth), 0);
		bubble.AddChild(label);
		row.AddChild(bubble);
		return new RenderedMessage(row, label, width);
	}

	private void UpdateEmptyVisibility()
	{
		_empty.Visible = _messages.Count == 0;
		_scroll.Visible = _messages.Count > 0;
	}

	private float CurrentMaxBubbleWidth() =>
		Math.Clamp((GetViewportRect().Size.X - 500) * 0.7f + 305, 305, 540);

	private void ResizeMessageBubbles()
	{
		var maxWidth = CurrentMaxBubbleWidth();
		foreach (var rendered in _renderedMessages)
			rendered.Label.CustomMinimumSize = new Vector2(Math.Clamp(rendered.Width, 29f, maxWidth), 0);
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
		_connect.Disabled = _disconnecting || (_session is null && !HasSelectedBot());
		_connect.Text = _disconnecting ? "断开中…" : _session is null ? "连接" : "断开";
		var target = ScreenReadTarget();
		_screenRead.Disabled = !_screenCapture.IsSupported || target is null || _loggingIn || _disconnecting;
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
		if (message.Length > 220)
		{
			var take = char.IsHighSurrogate(message[219]) ? 219 : 220;
			_error.Text = message[..take] + "…";
		}
		else
		{
			_error.Text = message;
		}
		_error.TooltipText = message;
		_error.Show();
	}

	private static int CountRunes(string text)
	{
		var count = 0;
		foreach (var _ in text.EnumerateRunes())
			count++;
		return count;
	}

	private static string ReadParts(JsonElement message)
	{
		if (!message.TryGetProperty("parts", out var parts) || parts.ValueKind != JsonValueKind.Array)
			return "";

		var builder = new StringBuilder();
		var truncated = false;
		foreach (var part in parts.EnumerateArray())
		{
			var segment = ReadText(part, "kind") switch
			{
				"text" => ReadText(part, "text"),
				"image" => "[图片]",
				_ => ""
			};
			if (segment.Length == 0)
				continue;
			var remaining = MaxDisplayMessageChars - builder.Length;
			if (remaining <= 0)
			{
				truncated = true;
				break;
			}
			if (segment.Length > remaining)
			{
				var take = remaining;
				if (take > 0 && char.IsHighSurrogate(segment[take - 1]))
					take--;
				builder.Append(segment, 0, take);
				truncated = true;
				break;
			}
			builder.Append(segment);
		}
		if (truncated)
			builder.Append('…');
		return builder.ToString();
	}

	private static bool IsTrue(JsonElement node, string key) =>
		node.ValueKind == JsonValueKind.Object && node.TryGetProperty(key, out var value) &&
		value.ValueKind == JsonValueKind.True;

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
