const test = require('tape');
const WebSocket = require('ws');
const connect = require('../../src/connect');

test('a reconnect delivers the new snapshot and offers the session credential again', (t) => {
  const server = new WebSocket.Server({host: '127.0.0.1', port: 0});
  let connections = 0;
  const received = [];
  server.on('connection', (ws, request) => {
    t.deepEqual(request.headers['sec-websocket-protocol'].split(/,\s*/), ['ws', 'ub-token.test']);
    connections++;
    ws.send('not a message');
    ws.send(JSON.stringify({type: 'STATE', payload: connections}));
  });
  server.on('listening', () => {
    const close = connect('ws://127.0.0.1:' + server.address().port, 'test', (event) => {
      received.push(event);
      if (received.length === 1) {
        for (const client of server.clients) client.terminate();
      } else {
        t.deepEqual(received, [{type: 'STATE', payload: 1}, {type: 'STATE', payload: 2}]);
        close();
        server.close(() => t.end());
      }
    }, WebSocket);
  });
});
