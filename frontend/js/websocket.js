/**
 * websocket.js — Módulo de conexión WebSocket
 * Maneja la conexión en tiempo real con reconexión automática.
 */
const WS = (() => {
  let _ws = null;
  let _channelId = null;
  let _onMessage = null;
  let _onStatus = null;
  let _reconnectTimer = null;
  let _retries = 0;
  const MAX_RETRIES = 5;

  function connect(channelId, onMessage, onStatus) {
    disconnect(); // Limpiar conexión anterior
    _channelId = channelId;
    _onMessage = onMessage;
    _onStatus = onStatus;
    _retries = 0;
    _doConnect();
  }

  function _doConnect() {
    const token = localStorage.getItem('riwi_access_token');
    if (!token || !_channelId) return;

    const protocol = location.protocol === 'https:' ? 'wss:' : 'ws:';
    const url = `${protocol}//${location.host}/api/v1/ws/${_channelId}?token=${token}`;

    _ws = new WebSocket(url);

    _ws.onopen = () => {
      _retries = 0;
      if (_onStatus) _onStatus('connected');
    };

    _ws.onmessage = (event) => {
      try {
        const data = JSON.parse(event.data);
        if (_onMessage) _onMessage(data);
      } catch (e) {
        console.error('WS parse error:', e);
      }
    };

    _ws.onclose = (event) => {
      if (event.code === 4001 || event.code === 4003) {
        // Auth/permission error — no reconectar
        if (_onStatus) _onStatus('error');
        return;
      }
      if (_retries < MAX_RETRIES) {
        _retries++;
        if (_onStatus) _onStatus('reconnecting');
        const delay = Math.min(1000 * Math.pow(2, _retries), 10000);
        _reconnectTimer = setTimeout(_doConnect, delay);
      } else {
        if (_onStatus) _onStatus('error');
      }
    };

    _ws.onerror = () => {}; // onclose se dispara después
  }

  function send(content) {
    if (_ws && _ws.readyState === WebSocket.OPEN) {
      _ws.send(JSON.stringify({ content }));
      return true;
    }
    return false;
  }

  function disconnect() {
    clearTimeout(_reconnectTimer);
    if (_ws) {
      _ws.onclose = null; // Evitar reconexión
      _ws.close();
      _ws = null;
    }
    _channelId = null;
  }

  return { connect, send, disconnect };
})();
