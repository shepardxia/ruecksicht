'use strict';

// A connection belongs to one consumer. Each handshake starts with a fresh snapshot.
module.exports = function connect(url, token, onMessage, Socket = WebSocket) {
  const protocols = token ? ['ws', 'ub-token.' + token] : ['ws'];
  let socket;
  let retry;

  function open() {
    socket = new Socket(url, protocols);
    socket.onmessage = ({data}) => {
      let event;
      try {
        event = JSON.parse(data);
      } catch (_) {
        return;
      }
      if (event && typeof event.type === 'string') onMessage(event);
    };
    socket.onerror = (error) => console.error(error);
    socket.onclose = () => { retry = setTimeout(open, 1000); };
  }

  open();
  return function close() {
    clearTimeout(retry);
    socket.onclose = null;
    socket.onmessage = null;
    socket.close();
  };
};
