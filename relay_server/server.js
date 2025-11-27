import http from 'http';
import { WebSocketServer } from 'ws';

const port = process.env.PORT || 8080;
const pingInterval = Number(process.env.PING_INTERVAL_MS ?? 30000);

const server = http.createServer();
const wss = new WebSocketServer({ server, path: '/ws' });

const clients = new Map(); // ws -> { username, role }

function broadcast(source, payload) {
  const json = JSON.stringify({
    ...payload,
    serverTimestamp: Date.now(),
  });

  for (const [socket] of clients) {
    if (socket !== source && socket.readyState === socket.OPEN) {
      socket.send(json);
    }
  }
}

function heartbeat() {
  for (const [socket, meta] of clients) {
    if (meta.isAlive === false) {
      clients.delete(socket);
      socket.terminate();
      continue;
    }

    meta.isAlive = false;
    try {
      socket.ping();
    } catch (_) {
      clients.delete(socket);
    }
  }
}

wss.on('connection', (ws) => {
  clients.set(ws, { isAlive: true });

  ws.on('pong', () => {
    const meta = clients.get(ws);
    if (meta) {
      meta.isAlive = true;
    }
  });

  ws.on('message', (data) => {
    try {
      const packet = JSON.parse(data.toString());
      if (packet.type === 'register') {
        clients.set(ws, {
          ...clients.get(ws),
          username: packet.username,
          role: packet.role,
          isAlive: true,
        });

        ws.send(JSON.stringify({'type': 'register_ack'}));
        return;
      }

      const meta = clients.get(ws);
      if (!meta?.username) {
        return;
      }

      broadcast(ws, packet);
    } catch (err) {
      console.error('Invalid packet', err);
    }
  });

  ws.on('close', () => {
    clients.delete(ws);
  });
});

setInterval(heartbeat, pingInterval);

server.listen(port, () => {
  console.log(`GeoCodeX relay listening on port ${port}`);
});

