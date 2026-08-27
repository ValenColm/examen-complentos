/**
 * api.js — Capa de comunicación con el backend REST
 * Centraliza todas las llamadas HTTP y maneja tokens JWT.
 */
const API = (() => {
  const BASE = '/api/v1';

  function _getToken() {
    return localStorage.getItem('riwi_access_token');
  }

  function _getRefreshToken() {
    return localStorage.getItem('riwi_refresh_token');
  }

  function _saveTokens(data) {
    localStorage.setItem('riwi_access_token', data.access_token);
    localStorage.setItem('riwi_refresh_token', data.refresh_token);
    localStorage.setItem('riwi_user', JSON.stringify(data.user));
  }

  function getUser() {
    try {
      return JSON.parse(localStorage.getItem('riwi_user'));
    } catch { return null; }
  }

  function clearSession() {
    localStorage.removeItem('riwi_access_token');
    localStorage.removeItem('riwi_refresh_token');
    localStorage.removeItem('riwi_user');
  }

  async function _fetch(url, options = {}) {
    const token = _getToken();
    const headers = { 'Content-Type': 'application/json', ...options.headers };
    if (token) headers['Authorization'] = `Bearer ${token}`;

    let res = await fetch(`${BASE}${url}`, { ...options, headers });

    // Si expiró, intentar refresh
    if (res.status === 401 && _getRefreshToken()) {
      const refreshed = await _refreshToken();
      if (refreshed) {
        headers['Authorization'] = `Bearer ${_getToken()}`;
        res = await fetch(`${BASE}${url}`, { ...options, headers });
      }
    }

    return res;
  }

  async function _refreshToken() {
    try {
      const res = await fetch(`${BASE}/auth/refresh`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ refresh_token: _getRefreshToken() })
      });
      if (res.ok) {
        const data = await res.json();
        _saveTokens(data);
        return true;
      }
    } catch (e) {
      console.error('Refresh token failed:', e);
    }
    clearSession();
    return false;
  }

  // ── Public API ──
  async function login(email, password) {
    const res = await fetch(`${BASE}/auth/login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ email, password })
    });
    if (!res.ok) throw new Error(res.status === 401 ? 'invalid' : 'server');
    const data = await res.json();
    _saveTokens(data);
    return data;
  }

  async function getChannels() {
    const res = await _fetch('/channels/');
    if (!res.ok) throw new Error('channels_error');
    return await res.json();
  }

  async function getMessages(channelId, cursorCreatedAt, cursorId) {
    let url = `/channels/${channelId}/messages?limit=30`;
    if (cursorCreatedAt) url += `&cursor_created_at=${cursorCreatedAt}`;
    if (cursorId) url += `&cursor_id=${cursorId}`;
    const res = await _fetch(url);
    if (!res.ok) throw new Error('messages_error');
    return await res.json();
  }

  async function askCopilot(question) {
    const res = await _fetch('/copilot/ask', {
      method: 'POST',
      body: JSON.stringify({ question })
    });
    if (!res.ok) throw new Error('copilot_error');
    return await res.json();
  }

  return { login, getChannels, getMessages, askCopilot, getUser, clearSession, _getToken: _getToken };
})();
