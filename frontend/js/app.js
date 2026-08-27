/**
 * app.js — Controlador principal del frontend
 * Orquesta login, canales, chat WS, copiloto y perfil.
 */
document.addEventListener('DOMContentLoaded', async () => {
  // ── Inicializar i18n ─────────────────────────────────────────
  await I18n.load(I18n.currentLang());
  I18n.applyToDOM();

  // ── Refs DOM ─────────────────────────────────────────────────
  const loginPage     = document.getElementById('login-page');
  const appPage       = document.getElementById('app-page');
  const loginForm     = document.getElementById('login-form');
  const loginError    = document.getElementById('login-error');
  const loginBtn      = document.getElementById('login-btn');
  const langToggle    = document.getElementById('lang-toggle');
  const channelsList  = document.getElementById('channels-list');
  const chatHeader    = document.getElementById('chat-channel-name');
  const wsStatus      = document.getElementById('ws-status');
  const messagesEl    = document.getElementById('messages');
  const chatState     = document.getElementById('chat-state');
  const chatInputBar  = document.getElementById('chat-input-bar');
  const msgInput      = document.getElementById('msg-input');
  const sendBtn       = document.getElementById('send-btn');
  const loadMoreBtn   = document.getElementById('load-more-btn');
  const copilotMsgs   = document.getElementById('copilot-messages');
  const copilotInput  = document.getElementById('copilot-input');
  const copilotSendBtn= document.getElementById('copilot-send-btn');
  const profileBtn    = document.getElementById('profile-btn');
  const profileModal  = document.getElementById('profile-modal');
  const profileClose  = document.getElementById('profile-close');

  // ── State ────────────────────────────────────────────────────
  let currentChannel = null;
  let messageCursorCreatedAt = null;
  let messageCursorId = null;
  let hasMoreMessages = true;
  let currentUser = null;

  // ── Routing: si hay token → app, si no → login ──────────────
  function showLogin() {
    loginPage.style.display = 'flex';
    appPage.classList.remove('active');
    WS.disconnect();
  }

  function showApp() {
    loginPage.style.display = 'none';
    appPage.classList.add('active');
    currentUser = API.getUser();
    renderUserInfo();
    loadChannels();
  }

  if (API.getUser()) {
    showApp();
  } else {
    showLogin();
  }

  // ── Login ────────────────────────────────────────────────────
  loginForm.addEventListener('submit', async (e) => {
    e.preventDefault();
    const email = document.getElementById('login-email').value.trim();
    const password = document.getElementById('login-password').value;

    if (!email || !password) {
      showLoginError(I18n.t('login.error_empty'));
      return;
    }

    loginBtn.disabled = true;
    loginBtn.textContent = '...';
    hideLoginError();

    try {
      await API.login(email, password);
      showApp();
    } catch (err) {
      if (err.message === 'invalid') {
        showLoginError(I18n.t('login.error_invalid'));
      } else {
        showLoginError(I18n.t('login.error_server'));
      }
    } finally {
      loginBtn.disabled = false;
      loginBtn.textContent = I18n.t('login.submit');
    }
  });

  function showLoginError(msg) {
    loginError.textContent = msg;
    loginError.classList.add('visible');
  }
  function hideLoginError() { loginError.classList.remove('visible'); }

  // ── Language toggle ──────────────────────────────────────────
  langToggle.addEventListener('click', async () => {
    const newLang = I18n.currentLang() === 'es' ? 'en' : 'es';
    await I18n.load(newLang);
    I18n.applyToDOM();
    langToggle.textContent = newLang.toUpperCase();
  });

  // ── Logout ───────────────────────────────────────────────────
  document.getElementById('logout-btn').addEventListener('click', () => {
    API.clearSession();
    WS.disconnect();
    showLogin();
  });

  // ── Channels ─────────────────────────────────────────────────
  async function loadChannels() {
    try {
      const channels = await API.getChannels();
      channelsList.innerHTML = '';
      if (channels.length === 0) {
        channelsList.innerHTML = `<li style="padding:12px 18px;color:var(--text-muted);font-size:.85rem;">${I18n.t('sidebar.no_channels')}</li>`;
        return;
      }
      channels.forEach(ch => {
        const li = document.createElement('li');
        li.className = 'channel-item';
        li.dataset.id = ch.id;
        li.innerHTML = `
          <div class="channel-icon">${ch.is_private ? '🔒' : '#'}</div>
          <span class="channel-name">${ch.name}</span>
          ${ch.is_private ? '<span class="channel-badge">Privado</span>' : ''}
        `;
        li.addEventListener('click', () => selectChannel(ch));
        channelsList.appendChild(li);
      });
    } catch (e) {
      console.error('Error loading channels:', e);
    }
  }

  function selectChannel(channel) {
    currentChannel = channel;
    messageCursorCreatedAt = null;
    messageCursorId = null;
    hasMoreMessages = true;

    // Active state
    channelsList.querySelectorAll('.channel-item').forEach(el => el.classList.remove('active'));
    channelsList.querySelector(`[data-id="${channel.id}"]`)?.classList.add('active');

    // Header
    chatHeader.textContent = `# ${channel.name}`;
    chatInputBar.style.display = 'flex';

    // Clear and load messages
    messagesEl.innerHTML = '';
    showChatState('loading');
    loadMessages(true);

    // Connect WebSocket
    WS.connect(channel.id, handleWSMessage, handleWSStatus);
  }

  // ── Messages ─────────────────────────────────────────────────
  async function loadMessages(initial = false) {
    if (!currentChannel) return;
    try {
      const msgs = await API.getMessages(
        currentChannel.id,
        messageCursorCreatedAt,
        messageCursorId
      );

      if (msgs.length === 0) {
        hasMoreMessages = false;
        if (initial) showChatState('empty');
        loadMoreBtn.style.display = 'none';
        return;
      }

      hideChatState();
      loadMoreBtn.style.display = hasMoreMessages && msgs.length >= 30 ? 'block' : 'none';

      // Update cursors for keyset pagination
      const oldest = msgs[msgs.length - 1];
      messageCursorCreatedAt = oldest.created_at;
      messageCursorId = oldest.id;

      // Save scroll position for prepending
      const prevScrollHeight = messagesEl.scrollHeight;

      // Render (messages come newest-first, we reverse for display)
      const reversed = [...msgs].reverse();
      const fragment = document.createDocumentFragment();
      reversed.forEach(msg => fragment.appendChild(createMessageEl(msg)));

      if (initial) {
        messagesEl.appendChild(fragment);
        messagesEl.scrollTop = messagesEl.scrollHeight;
      } else {
        // Prepend older messages preserving scroll position
        messagesEl.insertBefore(fragment, messagesEl.firstChild);
        messagesEl.scrollTop = messagesEl.scrollHeight - prevScrollHeight;
      }

    } catch (e) {
      console.error('Error loading messages:', e);
      if (initial) showChatState('error');
    }
  }

  loadMoreBtn.addEventListener('click', () => loadMessages(false));

  function createMessageEl(msg) {
    const div = document.createElement('div');
    const isOwn = msg.sender_id === currentUser?.id;
    div.className = `message ${isOwn ? 'own' : ''}`;
    div.dataset.id = msg.id;

    const time = new Date(msg.created_at).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
    const statusClass = msg.status || 'sent';
    const statusText = I18n.t(`chat.status_${statusClass}`);

    div.innerHTML = `
      <div class="msg-header">
        <span class="sender">${isOwn ? '' : (escapeHtml(msg.sender_name) || msg.sender_id?.substring(0, 8) || '?')}</span>
        <span class="time">${time}</span>
      </div>
      <div class="content">${msg.is_deleted ? I18n.t('chat.deleted') : escapeHtml(msg.content)}</div>
      ${isOwn ? `<div class="msg-status ${statusClass}">${statusText}</div>` : ''}
    `;

    return div;
  }

  function showChatState(type) {
    const icons = { loading: '⏳', empty: '💬', error: '⚠️' };
    const texts = {
      loading: I18n.t('chat.loading'),
      empty:   I18n.t('chat.empty'),
      error:   I18n.t('chat.error')
    };
    chatState.innerHTML = `
      <div class="state-screen">
        <div class="icon">${icons[type]}</div>
        <div class="text">${texts[type]}</div>
      </div>
    `;
    chatState.style.display = 'flex';
    messagesEl.style.display = 'none';
  }

  function hideChatState() {
    chatState.style.display = 'none';
    messagesEl.style.display = 'flex';
  }

  // ── Send message ─────────────────────────────────────────────
  function sendMessage() {
    const content = msgInput.value.trim();
    if (!content || !currentChannel) return;

    // Optimistic UI: render pending message immediately
    const tempId = 'temp-' + Date.now();
    const pendingMsg = {
      id: tempId,
      sender_id: currentUser?.id,
      content: content,
      status: 'pending',
      is_deleted: false,
      created_at: new Date().toISOString()
    };

    hideChatState();
    const el = createMessageEl(pendingMsg);
    el.dataset.tempId = tempId;
    messagesEl.appendChild(el);
    messagesEl.scrollTop = messagesEl.scrollHeight;
    msgInput.value = '';

    // Send via WebSocket
    const sent = WS.send(content);
    if (!sent) {
      // Mark as failed
      const statusEl = el.querySelector('.msg-status');
      if (statusEl) {
        statusEl.className = 'msg-status failed';
        statusEl.textContent = I18n.t('chat.status_failed');
      }
    }
  }

  sendBtn.addEventListener('click', sendMessage);
  msgInput.addEventListener('keydown', (e) => {
    if (e.key === 'Enter' && !e.shiftKey) {
      e.preventDefault();
      sendMessage();
    }
  });

  // ── WebSocket handlers ───────────────────────────────────────
  function handleWSMessage(data) {
    if (data.type === 'message') {
      // Remove pending temp message if this is our own message
      if (data.sender_id === currentUser?.id) {
        const tempEls = messagesEl.querySelectorAll('[data-temp-id]');
        if (tempEls.length > 0) {
          // Remove the oldest pending temp
          tempEls[0].remove();
        }
      }

      // Append confirmed message
      hideChatState();
      const confirmed = {
        id: data.id,
        sender_id: data.sender_id,
        content: data.content,
        status: 'sent',
        is_deleted: false,
        created_at: data.created_at
      };
      messagesEl.appendChild(createMessageEl(confirmed));
      messagesEl.scrollTop = messagesEl.scrollHeight;
    }
    // System events (user_connected/disconnected) — silently handled
  }

  function handleWSStatus(status) {
    wsStatus.className = `ws-status ${status}`;
    wsStatus.textContent = status === 'connected'
      ? I18n.t('chat.connected')
      : I18n.t('chat.reconnecting');
  }

  // ── Copilot ──────────────────────────────────────────────────
  function sendCopilotQuestion() {
    const q = copilotInput.value.trim();
    if (!q) return;

    // Render user message
    const userDiv = document.createElement('div');
    userDiv.className = 'copilot-msg user';
    userDiv.textContent = q;
    copilotMsgs.appendChild(userDiv);
    copilotInput.value = '';

    // Loading
    const loadingDiv = document.createElement('div');
    loadingDiv.className = 'copilot-msg bot';
    loadingDiv.textContent = I18n.t('copilot.loading');
    copilotMsgs.appendChild(loadingDiv);
    copilotMsgs.scrollTop = copilotMsgs.scrollHeight;

    API.askCopilot(q)
      .then(res => {
        loadingDiv.innerHTML = escapeHtml(res.answer || res.response || 'Sin respuesta');
        if (res.sources && res.sources.length > 0) {
          loadingDiv.innerHTML += `<div class="source">${I18n.t('copilot.source')}: ${res.sources.map(s => escapeHtml(s)).join(', ')}</div>`;
        }
      })
      .catch(() => {
        loadingDiv.textContent = I18n.t('copilot.error');
        loadingDiv.style.borderColor = 'rgba(239,68,68,.3)';
        loadingDiv.style.background = 'rgba(239,68,68,.08)';
      })
      .finally(() => {
        copilotMsgs.scrollTop = copilotMsgs.scrollHeight;
      });
  }

  copilotSendBtn.addEventListener('click', sendCopilotQuestion);
  copilotInput.addEventListener('keydown', (e) => {
    if (e.key === 'Enter') { e.preventDefault(); sendCopilotQuestion(); }
  });

  // ── Profile ──────────────────────────────────────────────────
  profileBtn.addEventListener('click', () => {
    const u = currentUser;
    if (!u) return;
    document.getElementById('profile-avatar-letter').textContent = (u.full_name || u.username || '?')[0].toUpperCase();
    document.getElementById('profile-fullname').textContent = u.full_name || u.username;
    document.getElementById('profile-username-val').textContent = u.username;
    document.getElementById('profile-email-val').textContent = u.email;
    document.getElementById('profile-role-val').textContent = u.role === 'admin' ? I18n.t('profile.admin') : I18n.t('profile.member');
    document.getElementById('profile-since-val').textContent = new Date(u.created_at).toLocaleDateString();
    profileModal.classList.add('visible');
  });

  profileClose.addEventListener('click', () => profileModal.classList.remove('visible'));
  profileModal.addEventListener('click', (e) => {
    if (e.target === profileModal) profileModal.classList.remove('visible');
  });

  function renderUserInfo() {
    const u = currentUser;
    if (!u) return;
    document.getElementById('user-avatar-letter').textContent = (u.full_name || u.username || '?')[0].toUpperCase();
    document.getElementById('user-display-name').textContent = u.full_name || u.username;
  }

  // ── Utils ────────────────────────────────────────────────────
  function escapeHtml(str) {
    const div = document.createElement('div');
    div.textContent = str;
    return div.innerHTML;
  }
});
