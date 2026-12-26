// DIR-868L-2x2 Control Center — Alpine.js + uPlot + Web Audio API (100% offline-first)

const SoundFX = {
  ctx: null,
  play(type, enabled) {
    if (!enabled) return;
    try {
      if (!this.ctx) this.ctx = new (window.AudioContext || window.webkitAudioContext)();
      const osc = this.ctx.createOscillator();
      const gain = this.ctx.createGain();
      osc.connect(gain);
      gain.connect(this.ctx.destination);
      const now = this.ctx.currentTime;
      const map = { ok: [660, 880, 0.11], warn: [440, 330, 0.16], alert: [520, 260, 0.24], click: [740, 740, 0.05] };
      const [f1, f2, dur] = map[type] || map.ok;
      osc.type = type === 'alert' ? 'sawtooth' : 'sine';
      osc.frequency.setValueAtTime(f1, now);
      osc.frequency.exponentialRampToValueAtTime(f2, now + dur);
      gain.gain.setValueAtTime(0.06, now);
      gain.gain.exponentialRampToValueAtTime(0.001, now + dur);
      osc.start(now);
      osc.stop(now + dur);
    } catch (_) {}
  }
};

function dir868lApp() {
  return {
    tab: 'overview',
    theme: localStorage.getItem('dir868l_theme') || 'dark',
    soundOn: localStorage.getItem('dir868l_sound') !== '0',
    csrf: '',
    loading: false,
    toasts: [],
    t: {
      hostname: 'DIR868L-2x2', firmware: '-', wan_ip: '-', wan_gw: '-', lan_ip: '10.0.0.1',
      uptime_sec: 0, load: ['0', '0', '0'], cpu_temp: 0,
      ram_kb: { total: 256000, avail: 0, used: 0 },
      nvram: { used: 0, limit: 32768, pct: 0 },
      jffs_kb: { total: 98304, used: 0, free: 0 },
      conntrack: { active: 0, max: 15960 },
      net_bytes: { wan_rx: 0, wan_tx: 0, lan_rx: 0, lan_tx: 0 },
      wan_down: false, led_manual: false, ctf_loaded: false,
      wifi: { eth1: { txchain: '5', rxchain: '5', isup: false }, eth2: { txchain: '5', rxchain: '5', isup: false } }
    },
    prevNet: null,
    prevTs: 0,
    rate: { rxMbps: 0, txMbps: 0 },
    chart: null,
    chartData: [[], [], []],
    healthChart: null,
    healthData: [[], [], []],
    notifPerm: ('Notification' in window) ? Notification.permission : 'denied',

    aclMode: 'monitor',
    clients: [],
    clientFilter: '',
    knownMacs: new Set(),
    macForm: { action: 'add', mac: '', person: '', comment: '', static_ip: 'dhcp' },

    wifi: { wl0: {}, wl1: {} },
    sys: { backups: [] },
    tg: { telegram_configured: false, ai_configured: false, ai_provider: 'gemini', ai_model: 'gemini-2.5-flash' },
    tgForm: { bot_token: '', chat_id: '' },
    aiForm: { provider: 'gemini', api_key: '', model: 'gemini-2.5-flash', base_url: '' },
    chatInput: '',
    chatLog: [{ from: 'bot', text: '[FastPath · 0 tokens] Consola lista. Pregunte sobre temperatura, nvram, wifi, conntrack, heal, seguridad o herramientas.' }],
    entware: { installed: false, packages: [] },
    entwarePkg: '',
    entwareOut: '',
    portal: { nocat_enable: false, splash_exists: false, splash_path: '/jffs/nocat/splash.html', splash_size: 0, users: [], sessions: [] },
    userForm: { user: '', password: '', hours: '8', comment: '' },
    netCfg: { ports: [], vlans: [], dhcp_start: '', dhcp_end: '', dhcp_lease: '1440', ipv6_service: '', portforward: [] },
    pfForm: { proto: '1', ext: '', int: '', ip: '', desc: '' },
    toolForm: { tool: 'ping', target: '1.1.1.1' },
    toolOut: '',
    logSrc: 'syslog',
    logLines: [],
    kb: null,

    async init() {
      document.documentElement.setAttribute('data-theme', this.theme);
      await this.refreshAll();
      this.$nextTick(() => this.initChart());
      setInterval(() => {
        if (document.visibilityState === 'visible') {
          this.fetchTelemetry();
          if (this.tab === 'clients' || this.tab === 'overview') this.fetchClients();
        }
      }, 2500);
    },

    toggleTheme() {
      this.theme = this.theme === 'dark' ? 'light' : 'dark';
      localStorage.setItem('dir868l_theme', this.theme);
      document.documentElement.setAttribute('data-theme', this.theme);
      SoundFX.play('click', this.soundOn);
    },

    toggleSound() {
      this.soundOn = !this.soundOn;
      localStorage.setItem('dir868l_sound', this.soundOn ? '1' : '0');
      if (this.soundOn) SoundFX.play('ok', true);
    },

    async enableBrowserNotifs() {
      if (!('Notification' in window)) return this.notify('Navegador sin soporte de notificaciones.', true);
      const p = await Notification.requestPermission();
      this.notifPerm = p;
      this.notify(p === 'granted' ? 'Notificaciones de escritorio activadas.' : 'Permiso de notificaciones denegado.', p !== 'granted');
    },

    notify(msg, isErr = false) {
      const id = Date.now() + Math.random();
      this.toasts.push({ id, msg, isErr });
      SoundFX.play(isErr ? 'alert' : 'ok', this.soundOn);
      setTimeout(() => { this.toasts = this.toasts.filter(x => x.id !== id); }, 4200);
      if (!isErr && 'Notification' in window && Notification.permission === 'granted') {
        try { new Notification('DIR-868L-2x2', { body: msg }); } catch (_) {}
      }
    },

    async api(route, payload = null) {
      const opts = payload
        ? { method: 'POST', headers: { 'Content-Type': 'application/json', 'X-CSRF-Token': this.csrf }, body: JSON.stringify(payload) }
        : { method: 'GET' };
      const res = await fetch(`/api/index.php?r=${encodeURIComponent(route)}`, opts);
      const json = await res.json();
      if (json.meta && json.meta.csrf) this.csrf = json.meta.csrf;
      if (!json.success) throw new Error(json.error || 'Error de API');
      return json.data;
    },

    async refreshAll() {
      await Promise.allSettled([
        this.fetchTelemetry(), this.fetchClients(), this.fetchWifi(),
        this.fetchSystem(), this.fetchNetwork(), this.fetchTelegram(), this.fetchEntware(), this.fetchPortal(), this.fetchKb(), this.fetchLogs()
      ]);
    },

    async fetchTelemetry() {
      try {
        const d = await this.api('telemetry');
        const now = Date.now() / 1000;
        if (this.prevNet && this.prevTs > 0 && now > this.prevTs) {
          const dt = now - this.prevTs;
          const rx = Math.max(0, (d.net_bytes.wan_rx - this.prevNet.wan_rx) * 8 / dt / 1e6);
          const tx = Math.max(0, (d.net_bytes.wan_tx - this.prevNet.wan_tx) * 8 / dt / 1e6);
          this.rate = { rxMbps: +rx.toFixed(2), txMbps: +tx.toFixed(2) };
          this.pushChartPoint(Math.floor(now), this.rate.rxMbps, this.rate.txMbps);
        }
        this.prevNet = d.net_bytes;
        this.prevTs = now;
        this.t = d;
        this.pushHealthPoint(Math.floor(now), d.cpu_temp, d.conntrack.active);
      } catch (_) {}
    },

    initChart() {
      const host = document.getElementById('wanChart');
      if (host && typeof uPlot !== 'undefined') {
        host.innerHTML = '';
        this.chart = new uPlot({
          width: Math.max(280, host.clientWidth - 8),
          height: 205,
          scales: { x: { time: true }, y: { auto: true } },
          axes: [
            { stroke: '#94a3b8', grid: { stroke: 'rgba(148,163,184,0.1)' } },
            { stroke: '#94a3b8', grid: { stroke: 'rgba(148,163,184,0.1)' }, label: 'Mbps' }
          ],
          series: [
            {},
            { label: 'WAN Rx (Mbps)', stroke: '#00c7e2', fill: 'rgba(0,199,226,0.15)', width: 2 },
            { label: 'WAN Tx (Mbps)', stroke: '#8b5cf6', fill: 'rgba(139,92,246,0.15)', width: 2 }
          ]
        }, this.chartData, host);
      }
      const hHost = document.getElementById('healthChart');
      if (hHost && typeof uPlot !== 'undefined') {
        hHost.innerHTML = '';
        this.healthChart = new uPlot({
          width: Math.max(280, hHost.clientWidth - 8),
          height: 180,
          scales: { x: { time: true }, y: { auto: true } },
          axes: [
            { stroke: '#94a3b8', grid: { stroke: 'rgba(148,163,184,0.1)' } },
            { stroke: '#94a3b8', grid: { stroke: 'rgba(148,163,184,0.1)' } }
          ],
          series: [
            {},
            { label: 'CPU °C', stroke: '#f59e0b', fill: 'rgba(245,158,11,0.12)', width: 2 },
            { label: 'Conntrack', stroke: '#10b981', width: 2 }
          ]
        }, this.healthData, hHost);
      }
    },

    pushHealthPoint(ts, temp, ct) {
      this.healthData[0].push(ts);
      this.healthData[1].push(temp);
      this.healthData[2].push(ct);
      if (this.healthData[0].length > 60) {
        this.healthData[0].shift(); this.healthData[1].shift(); this.healthData[2].shift();
      }
      if (this.healthChart) this.healthChart.setData(this.healthData);
    },

    pushChartPoint(ts, rx, tx) {
      this.chartData[0].push(ts);
      this.chartData[1].push(rx);
      this.chartData[2].push(tx);
      if (this.chartData[0].length > 60) {
        this.chartData[0].shift(); this.chartData[1].shift(); this.chartData[2].shift();
      }
      if (this.chart) this.chart.setData(this.chartData);
    },

    async fetchClients() {
      try {
        const d = await this.api('clients');
        this.aclMode = d.mode;
        if (this.knownMacs.size > 0) {
          for (const c of d.clients) {
            if (!this.knownMacs.has(c.mac) && c.online) {
              this.notify(`Nuevo cliente: ${c.hostname} (${c.mac})${c.randomized ? ' [MAC ALEATORIA]' : ''}`, c.randomized);
            }
          }
        }
        d.clients.forEach(c => this.knownMacs.add(c.mac));
        this.clients = d.clients;
      } catch (_) {}
    },

    get filteredClients() {
      const q = this.clientFilter.toLowerCase().trim();
      if (!q) return this.clients;
      return this.clients.filter(c =>
        `${c.mac} ${c.ip} ${c.hostname} ${c.person} ${c.comment}`.toLowerCase().includes(q)
      );
    },

    get maxSockets() {
      return Math.max(1, ...this.clients.map(c => c.sockets || 0));
    },

    editClient(c) {
      this.macForm = {
        action: c.registered ? 'edit' : 'add',
        mac: c.mac,
        person: c.person || c.hostname || '',
        comment: c.comment || '',
        static_ip: c.ip_mode === 'static' ? c.static_ip : 'dhcp'
      };
      SoundFX.play('click', this.soundOn);
    },

    async saveMac() {
      try {
        const r = await this.api('mac', this.macForm);
        this.notify(r.output || 'MAC guardada.');
        this.macForm = { action: 'add', mac: '', person: '', comment: '', static_ip: 'dhcp' };
        await this.fetchClients();
      } catch (e) { this.notify(e.message, true); }
    },

    async macAction(action, mac) {
      try {
        const r = await this.api('mac', { action, mac });
        this.notify(r.output || `MAC ${action} aplicado.`);
        await this.fetchClients();
      } catch (e) { this.notify(e.message, true); }
    },

    async setAclMode(mode) {
      try {
        await this.api('mac', { action: 'mode', mode });
        this.aclMode = mode;
        this.notify(`Modo MAC ACL cambiado a ${mode.toUpperCase()}.`);
      } catch (e) { this.notify(e.message, true); }
    },

    async fetchWifi() { try { this.wifi = await this.api('wifi'); } catch (_) {} },
    async saveWifi(band, restart = false) {
      try {
        const b = this.wifi[band];
        await this.api('wifi', { band, radio: b.radio, ssid: b.ssid, chanspec: b.chanspec, dtim: b.dtim, frameburst: b.frameburst, restart });
        this.notify(`Wi-Fi ${band} guardado (2x2 protegido).`);
        await this.fetchWifi();
      } catch (e) { this.notify(e.message, true); }
    },

    async fetchSystem() { try { this.sys = await this.api('system'); } catch (_) {} },
    async sysAction(action, extra = {}) {
      try {
        const r = await this.api('system', { action, ...extra });
        this.notify(r.output || `Accion ${action} ejecutada.`);
        await this.fetchSystem();
        await this.fetchTelemetry();
      } catch (e) { this.notify(e.message, true); }
    },

    async fetchTelegram() {
      try {
        this.tg = await this.api('telegram');
        this.aiForm.provider = this.tg.ai_provider || 'gemini';
        this.aiForm.model = this.tg.ai_model || 'gemini-2.5-flash';
      } catch (_) {}
    },
    async saveTelegram() {
      try {
        await this.api('telegram', { action: 'save_telegram', ...this.tgForm });
        this.tgForm = { bot_token: '', chat_id: '' };
        this.notify('Credenciales Telegram guardadas (chmod 600).');
        await this.fetchTelegram();
      } catch (e) { this.notify(e.message, true); }
    },
    async saveAi() {
      try {
        await this.api('telegram', { action: 'save_ai', ...this.aiForm });
        this.aiForm.api_key = '';
        this.notify('Configuracion del Agente IA guardada (chmod 600).');
        await this.fetchTelegram();
      } catch (e) { this.notify(e.message, true); }
    },
    async sendChat() {
      const q = this.chatInput.trim();
      if (!q) return;
      this.chatLog.push({ from: 'user', text: q });
      this.chatInput = '';
      try {
        const r = await this.api('telegram', { action: 'chat', query: q });
        this.chatLog.push({ from: 'bot', text: r.reply || 'Sin respuesta.' });
        SoundFX.play('ok', this.soundOn);
      } catch (e) {
        this.chatLog.push({ from: 'bot', text: `Error: ${e.message}` });
        SoundFX.play('alert', this.soundOn);
      }
    },

    async fetchEntware() { try { this.entware = await this.api('entware'); } catch (_) {} },
    async entwareAction(action, pkg = '') {
      try {
        this.entwareOut = 'Ejecutando...';
        const r = await this.api('entware', { action, pkg });
        this.entwareOut = r.output || 'Listo.';
        this.notify(`Entware (${action}) completado.`);
        await this.fetchEntware();
      } catch (e) { this.entwareOut = e.message; this.notify(e.message, true); }
    },
    async fetchPortal() { try { this.portal = await this.api('portal'); } catch (_) {} },
    async togglePortal() {
      try {
        const r = await this.api('portal', { action: 'toggle', enable: !this.portal.nocat_enable });
        this.portal.nocat_enable = r.nocat_enable;
        this.notify(`Portal Cautivo ${r.nocat_enable ? 'activado' : 'desactivado'}.`);
      } catch (e) { this.notify(e.message, true); }
    },
    async portalAction(action, extra = {}) {
      try {
        const r = await this.api('portal', { action, ...extra });
        this.notify(r.output || 'Accion de portal aplicada.');
        if (action === 'add_user') this.userForm = { user: '', password: '', hours: '8', comment: '' };
        await this.fetchPortal();
      } catch (e) { this.notify(e.message, true); }
    },
    async downloadBackup(name) {
      try {
        const r = await this.api('system', { action: 'backup_view', name });
        const blob = new Blob([r.content], { type: 'text/plain' });
        const a = document.createElement('a');
        a.href = URL.createObjectURL(blob);
        a.download = r.name;
        a.click();
        URL.revokeObjectURL(a.href);
        this.notify(`Respaldo ${name} descargado.`);
      } catch (e) { this.notify(e.message, true); }
    },
    async rebootRouter() {
      if (!confirm('¿Reiniciar el router D-Link DIR-868L-2x2 ahora?')) return;
      try {
        await this.api('system', { action: 'reboot', confirm: true });
        this.notify('Reiniciando router... Espere ~60 segundos.');
      } catch (e) { this.notify(e.message, true); }
    },
    async fetchNetwork() { try { this.netCfg = await this.api('network'); } catch (_) {} },
    async saveNetwork() {
      try {
        await this.api('network', { action: 'save_basic', dhcp_start: this.netCfg.dhcp_start, dhcp_end: this.netCfg.dhcp_end, dhcp_lease: this.netCfg.dhcp_lease, ipv6_service: this.netCfg.ipv6_service });
        this.notify('Configuración de red/DHCP/IPv6 guardada.');
      } catch (e) { this.notify(e.message, true); }
    },
    async addPortForward() {
      try {
        await this.api('network', { action: 'add_pf', ...this.pfForm });
        this.pfForm = { proto: '1', ext: '', int: '', ip: '', desc: '' };
        this.notify('Regla de reenvío de puertos agregada.');
        await this.fetchNetwork();
      } catch (e) { this.notify(e.message, true); }
    },
    async runNetTool() {
      try {
        this.toolOut = 'Ejecutando...';
        const r = await this.api('tools', this.toolForm);
        this.toolOut = r.output || 'Sin salida.';
        SoundFX.play('ok', this.soundOn);
      } catch (e) { this.toolOut = e.message; this.notify(e.message, true); }
    },
    async fetchLogs() { try { const d = await this.api(`logs&src=${this.logSrc}`); this.logLines = d.lines || []; } catch (_) {} },
    async fetchKb() { try { this.kb = await this.api('kb'); } catch (_) {} },

    fmtUptime(sec) {
      const d = Math.floor(sec / 86400), h = Math.floor((sec % 86400) / 3600), m = Math.floor((sec % 3600) / 60);
      return `${d}d ${h}h ${m}m`;
    }
  };
}
