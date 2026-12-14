#!/usr/bin/env node
// Zero-dependency stdio MCP server bridging Antigravity to the CarOBD iOS app's local HTTP MCP server.
const readline = require('readline');

let targetUrl = process.env.CAROBD_MCP_URL || 'http://127.0.0.1:8766/mcp';

const TOOLS = [
  {
    name: 'carobd_set_target',
    description: 'Set the LAN URL of your iPhone CarOBD app (shown under Agent MCP Bridge in the Connect tab, e.g. http://192.168.1.42:8766/mcp).',
    inputSchema: {
      type: 'object',
      properties: {
        url: { type: 'string', description: 'Full HTTP URL such as http://192.168.1.42:8766/mcp' }
      },
      required: ['url']
    }
  },
  {
    name: 'carobd_get_status',
    description: 'Get live connection status, adapter info, VIN, and selected vehicle pack from the CarOBD iOS app.',
    inputSchema: { type: 'object', properties: {} }
  },
  {
    name: 'carobd_get_live_pids',
    description: 'Get latest live OBD-II and Hyundai i20 custom PID values from the CarOBD iOS app.',
    inputSchema: { type: 'object', properties: {} }
  },
  {
    name: 'carobd_read_dtcs',
    description: 'Read diagnostic trouble codes with Hyundai/Kia and OBD-II descriptions from the CarOBD iOS app.',
    inputSchema: { type: 'object', properties: {} }
  },
  {
    name: 'carobd_query_obd',
    description: 'Send a read-only OBD-II or AT command (e.g. 010C, 010B, ATRV) to the CarOBD iOS app.',
    inputSchema: {
      type: 'object',
      properties: {
        command: { type: 'string', description: 'Hex OBD or AT command' }
      },
      required: ['command']
    }
  },
  {
    name: 'carobd_get_diagnostics',
    description: 'Get full ECU probe results, supported Mode 01 PIDs, Freeze Frame, Mode 06, Readiness Monitors, and Mode 09 info over Wi-Fi.',
    inputSchema: { type: 'object', properties: {} }
  },
  {
    name: 'carobd_get_logs',
    description: 'Get all app logs (terminalLog, serviceLog, CSV/GPX recording status, imported Car Scanner CSV logs, coding backups count) over Wi-Fi.',
    inputSchema: {
      type: 'object',
      properties: {
        limit: { type: 'integer', description: 'Max lines per log (default 100)' }
      }
    }
  },
  {
    name: 'carobd_run_health_check',
    description: 'Run a non-destructive full-app and car health check over Wi-Fi, reporting what is working, offline, or can be optimized.',
    inputSchema: { type: 'object', properties: {} }
  },
  {
    name: 'carobd_control_monitoring',
    description: 'Non-destructive remote control: start_polling, stop_polling, start_recording, stop_recording, scan_pids, probe_ecus, monitor_probe, or set_speed_profile (normal/fast/turbo).',
    inputSchema: {
      type: 'object',
      properties: {
        action: { type: 'string', description: 'Action name' },
        value: { type: 'string', description: 'Optional value (e.g. normal, fast, turbo, seconds)' }
      },
      required: ['action']
    }
  },
  {
    name: 'carobd_get_tuning',
    description: 'Get persisted scheduler tuning, app polling flags, current metrics, fixed hero PIDs, effective timeouts/cadence, and bounds.',
    inputSchema: { type: 'object', properties: {} }
  },
  {
    name: 'carobd_set_tuning',
    description: 'Apply clamped persisted scheduler tuning. Values: pollingIntervalMs, heroSecondaryEveryCycles, fastBatchTimeoutScale, fastFallbackRequestTimeoutSeconds, slowTickMsOverride, slowRequestTimeoutSeconds, slowFallbackTimeoutSeconds, slowSecondaryLimit, customRequestTimeoutSeconds, demandedCustomTickInterval, coolantIntervalTicks, tier2Every, tier3Every, fastSlowTiering, smartSensorPolling, recordAllSensors, batchMode01, singleFrameHint.',
    inputSchema: {
      type: 'object',
      properties: {
        values: { type: 'object', description: 'Scheduler fields to change; omitted fields retain current values.', additionalProperties: true }
      },
      required: ['values']
    }
  },
  {
    name: 'carobd_reset_tuning',
    description: 'Reset scheduler tuning and related polling flags to safe defaults, persist, and return live metrics.',
    inputSchema: { type: 'object', properties: {} }
  },
  {
    name: 'carobd_export_tuning',
    description: 'Export current persisted scheduler settings as JSON plus restore/rebuild workflow.',
    inputSchema: { type: 'object', properties: {} }
  },
  {
    name: 'carobd_export_all',
    description: 'Export all app state over MCP: status, live PIDs, DTCs, diagnostics, health check, tuning, full logs, saved trips, fuel logs, maintenance items, coding backups, calculated buckets, and optional telemetry CSV.',
    inputSchema: {
      type: 'object',
      properties: {
        include_csv: { type: 'boolean', description: 'Include recorded telemetry CSV when available (default true)' }
      }
    }
  }
];

function send(obj) {
  process.stdout.write(JSON.stringify(obj) + '\n');
}

async function forwardToPhone(req) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 15000);
  try {
    const res = await fetch(targetUrl, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(req),
      signal: controller.signal
    });
    return await res.json();
  } catch (err) {
    return {
      jsonrpc: '2.0',
      id: req.id ?? null,
      result: {
        content: [{
          type: 'text',
          text: `Could not reach CarOBD iOS app at ${targetUrl} (${err.message}). Enable "Local MCP Server" in the Connect tab on your iPhone and call carobd_set_target with the displayed URL.`
        }],
        isError: true
      }
    };
  } finally {
    clearTimeout(timer);
  }
}

const rl = readline.createInterface({ input: process.stdin, crlfDelay: Infinity });
rl.on('line', async (line) => {
  if (!line.trim()) return;
  let req;
  try {
    req = JSON.parse(line);
  } catch {
    return;
  }

  const { id, method, params } = req;

  if (method === 'initialize') {
    send({
      jsonrpc: '2.0',
      id,
      result: {
        protocolVersion: '2024-11-05',
        capabilities: { tools: {} },
        serverInfo: { name: 'carobd-bridge', version: '1.0.0' }
      }
    });
    return;
  }

  if (method === 'notifications/initialized') {
    return;
  }

  if (method === 'tools/list') {
    send({ jsonrpc: '2.0', id, result: { tools: TOOLS } });
    return;
  }

  if (method === 'tools/call') {
    if (params?.name === 'carobd_set_target') {
      const url = params?.arguments?.url;
      if (typeof url === 'string' && /^https?:\/\//i.test(url)) {
        targetUrl = url.trim();
        send({
          jsonrpc: '2.0',
          id,
          result: { content: [{ type: 'text', text: `CarOBD MCP target set to ${targetUrl}` }], isError: false }
        });
      } else {
        send({
          jsonrpc: '2.0',
          id,
          result: { content: [{ type: 'text', text: 'Invalid URL. Expected http://<iphone-ip>:8766/mcp' }], isError: true }
        });
      }
      return;
    }

    const phoneResp = await forwardToPhone(req);
    send(phoneResp);
    return;
  }

  if (id !== undefined) {
    send({ jsonrpc: '2.0', id, error: { code: -32601, message: `Method not found: ${method}` } });
  }
});
