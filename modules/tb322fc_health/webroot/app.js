'use strict';

const byId = id => document.getElementById(id);
const command = [
  'cd /data/adb/modules/tb322fc_health || exit 1',
  'uname -r',
  'if [ -x /data/adb/ksu/bin/busybox ]; then ASH_STANDALONE=1 /data/adb/ksu/bin/busybox sh ./checks.sh; else sh ./checks.sh; fi || exit 1',
  'for f in logs/previous.log logs/health.log; do if [ -s "$f" ]; then tail -n 300 "$f"; fi; done | tail -n 300'
].join('\n');

let records = [];
let samples = [];
let limit = 20;
let requestId = 0;

function readReport() {
  return new Promise((resolve, reject) => {
    if (!window.ksu || typeof window.ksu.exec !== 'function') {
      reject(new Error('Hãy mở WebUI từ trình quản lý module trên máy.'));
      return;
    }
    const callback = 'healthResult_' + (++requestId);
    const timer = setTimeout(() => {
      delete window[callback];
      reject(new Error('Quá thời gian đọc dữ liệu. Hãy thử lại.'));
    }, 15000);
    window[callback] = (code, stdout) => {
      clearTimeout(timer);
      delete window[callback];
      if (Number(code) === 0 && stdout) resolve(stdout);
      else reject(new Error('Không đọc được module. Hãy kiểm tra cài đặt và khởi động lại.'));
    };
    try {
      window.ksu.exec(command, '{}', callback);
    } catch {
      window[callback](1);
    }
  });
}

function element(tag, text, className) {
  const node = document.createElement(tag);
  node.textContent = text;
  if (className) node.className = className;
  return node;
}

function fields(line) {
  const result = Object.create(null);
  for (const match of line.matchAll(/(?:^|\s)([\w]+)=(.*?)(?=\s[\w]+=|$)/g)) {
    result[match[1]] = match[2];
  }
  return result;
}

function parseLog(line) {
  const match = line.match(/^(\d{4}-(\d\d)-(\d\d)T(\d\d:\d\d):\d\d\S*) (BOOT|SAMPLE|FEATURES)\b/);
  if (!match) return null;
  const warnings = [];
  if (line.includes(' WARN_REBOOT ')) warnings.push('Khởi động bất thường');
  if (line.includes(' WARN_THERMAL ')) warnings.push('Giới hạn nhiệt cao');
  if (line.includes(' CHECK_DMESG ')) warnings.push('Có dòng lỗi kernel');
  return { line, time: match[3] + '/' + match[2] + ' ' + match[4], type: match[5], warnings, data: fields(line) };
}

function value(input, unit = '') {
  return !input || input === 'NA' ? '—' : input + unit;
}

const charts = {
  battery_C: ['Nhiệt độ pin', ' °C'],
  battery: ['Mức pin', '%'],
  mem_available_MiB: ['RAM khả dụng', ' MiB']
};

function drawChart() {
  if (!samples.length) return;
  const metric = byId('metric').value;
  const [label, unit] = charts[metric];
  const points = samples.slice(-72);
  const values = points.map(sample => Number(sample.data[metric]));
  const valid = values.filter(Number.isFinite);
  const low = Math.min(...valid);
  const high = Math.max(...valid);
  const range = valid.length ? low + unit + ' – ' + high + unit + ' · ' + valid.length + ' mẫu' : 'Chưa có số đo';
  byId('chartTitle').textContent = label;
  byId('range').textContent = range;
  byId('start').textContent = points[0].time;
  byId('end').textContent = points.length > 1 ? points.at(-1).time : '';
  const canvas = byId('chart');
  canvas.setAttribute('aria-label', label + ' theo thứ tự mẫu, ' + range);
  const width = canvas.clientWidth, height = canvas.clientHeight;
  if (width < 12 || height <= 24) return;
  const scale = window.devicePixelRatio || 1;
  canvas.width = width * scale;
  canvas.height = height * scale;
  const ctx = canvas.getContext('2d');
  ctx.scale(scale, scale);
  ctx.fillStyle = '#30515d';
  for (let y = 12; y <= height - 12; y += (height - 24) / 3) ctx.fillRect(0, y, width, 1);
  ctx.strokeStyle = ctx.fillStyle = '#7cf1ce';
  ctx.lineWidth = 2.5;
  ctx.lineJoin = 'round';
  ctx.beginPath();
  let connected = false;
  values.forEach((v, i) => {
    if (!Number.isFinite(v)) { connected = false; return; }
    const x = 5 + (width - 10) * i / Math.max(values.length - 1, 1);
    const y = high === low ? height / 2 : 12 + (high - v) * (height - 24) / (high - low);
    if (connected) ctx.lineTo(x, y);
    else ctx.moveTo(x, y);
    if (!connected || !Number.isFinite(values[i + 1])) ctx.fillRect(x - 3, y - 3, 6, 6);
    connected = true;
  });
  ctx.stroke();
}

function stabilityGroups(boot, windowSamples) {
  const groups = [];
  function add(name, weight, passed, note) {
    groups.push({ name, weight, passed, note });
  }

  const reason = boot?.data.reason;
  const abnormal = boot?.line.includes(' WARN_REBOOT ') || /watchdog|kernel_panic/i.test(reason);
  const knownBoot = reason && !/^(NA|unknown)$/i.test(reason);
  add('Khởi động', 20, (abnormal || knownBoot) ? !abnormal : null,
    abnormal ? 'Có watchdog hoặc kernel panic ở lần khởi động trước' : value(reason));

  // The same message may remain in dmesg for many samples.
  const buffers = windowSamples.map(item => item.data.errors_mod_gpu_io_kernel)
    .filter(counts => /^\d+\/\d+\/\d+\/\d+$/.test(counts))
    .map(counts => counts.split('/').map(Number));
  const categories = [['Kernel', 25, 3], ['Lưu trữ I/O', 15, 2], ['GPU', 10, 1], ['Module', 10, 0]];
  for (const [name, weight, index] of categories) {
    const hasError = buffers.some(counts => counts[index] > 0);
    const note = hasError ? 'Có dòng lỗi trong bộ đệm' : 'Chưa thấy dòng lỗi';
    add(name, weight, buffers.length ? !hasError : null, buffers.length ? note : 'Thiếu nhật ký kernel');
  }

  const heat = windowSamples.filter(item => /^[0-6]$/.test(item.data.thermal));
  const hot = windowSamples.filter(item => /^[3-6]$/.test(item.data.thermal) || item.line.includes(' WARN_THERMAL '));
  const thermalNote = hot.length ? hot.length + ' mẫu có cảnh báo nhiệt' : 'Mức nhiệt dưới 3';
  add('Giới hạn nhiệt', 10, (heat.length || hot.length) ? !hot.length : null,
    heat.length || hot.length ? thermalNote : 'Thiếu số đo nhiệt');

  // Suspend stats are cumulative. Exclude failures before the first visible sample.
  const sleep = windowSamples.map(item => item.data.suspend_ok_fail)
    .filter(counts => /^\d+\/\d+$/.test(counts))
    .map(counts => counts.split('/').map(Number));
  let attempts = 0, failures = 0;
  for (let i = 1; i < sleep.length; i++) {
    const ok = sleep[i][0] - sleep[i - 1][0];
    const failed = sleep[i][1] - sleep[i - 1][1];
    if (ok < 0 || failed < 0) continue;
    attempts += ok + failed;
    failures += failed;
  }
  add('Chế độ ngủ', 10, attempts ? failures === 0 : null,
    attempts ? failures + '/' + attempts + ' lần ngủ thất bại' : 'Chưa đo được lần ngủ nào');
  return { groups, validBuffers: buffers.length };
}

function renderRating(boot) {
  const panel = byId('rating');
  panel.hidden = false;
  const recent = samples.slice(-72);
  const { groups, validBuffers } = stabilityGroups(boot, recent);
  let available = 0, earned = 0;
  const issues = [];
  const rows = groups.map(group => {
    const label = element('div', group.name);
    label.append(element('p', group.note));
    const row = element('div', '', 'row');
    let result = '—';
    if (group.passed !== null) {
      available += group.weight;
      if (group.passed) earned += group.weight;
      else issues.push(group.name);
      result = (group.passed ? group.weight : 0) + '/' + group.weight;
    }
    row.append(label, element('strong', result, group.passed === false ? 'deduction' : ''));
    return row;
  });
  byId('breakdown').replaceChildren(...rows);
  const ready = validBuffers >= 3 && validBuffers * 2 >= recent.length;
  const score = ready ? Math.round(earned * 100 / available) : null;
  byId('points').textContent = score ?? '—';
  byId('dial').style.setProperty('--score', (score ?? 0) + '%');
  byId('coverage').textContent = validBuffers + '/' + recent.length + ' mẫu có log kernel · ' +
    groups.filter(group => group.passed !== null).length + '/7 mục';
  panel.dataset.state = issues.length ? 'alert' : ready ? 'ok' : 'waiting';
  let verdict = 'Chưa thấy lỗi trong dữ liệu đã đọc';
  if (!ready) verdict = recent.length < 3 ? 'Đang chờ đủ 3 mẫu' : 'Thiếu mẫu có log kernel';
  if (issues.length) verdict = 'Cần xem lại · ' + issues.join(', ');
  byId('verdict').textContent = verdict;
}

function renderSummary() {
  byId('summary').hidden = !samples.length;
  if (!samples.length) return;
  const data = samples.at(-1).data;
  const metrics = [
    ['Pin', value(data.battery, '%')], ['Nhiệt độ pin', value(data.battery_C, ' °C')],
    ['RAM khả dụng', value(data.mem_available_MiB, ' MiB')], ['Module đã nạp', value(data.modules)]
  ];
  byId('metrics').replaceChildren(...metrics.map(([key, text]) => {
    const card = document.createElement('article');
    card.append(element('span', key), element('strong', text));
    return card;
  }));
  drawChart();
}

function renderLogs() {
  const filter = byId('filter').value;
  const filtered = records.filter(item => filter === 'all' || filter === item.type ||
    (filter === 'warnings' && item.warnings.length)).reverse();
  byId('total').textContent = filtered.length + ' bản ghi';
  const entries = byId('entries');
  entries.replaceChildren();
  if (!filtered.length) entries.append(element('p', 'Chưa có bản ghi phù hợp.'));
  for (const item of filtered.slice(0, limit)) {
    const data = item.data;
    const details = document.createElement('details');
    const summary = document.createElement('summary');
    let title = 'Cấu hình lúc khởi động';
    if (item.type === 'BOOT') title = 'Khởi động · ' + value(data.reason);
    if (item.type === 'SAMPLE') title = 'Pin ' + value(data.battery, '%') + ' · ' +
      value(data.battery_C, ' °C') + ' · Wi-Fi ' + value(data.wlan0);
    summary.append(element('time', item.time), element('span', item.warnings.join(' · ') || title,
      item.warnings.length ? 'warning' : ''));
    details.append(summary);
    if (item.type === 'SAMPLE') {
      const info = [
        'CPU online  ' + value(data.cpu_online) + '    Mức nhiệt  ' + value(data.thermal),
        'Ngủ thành công / thất bại  ' + value(data.suspend_ok_fail),
        'Lỗi module / GPU / I/O / kernel  ' + value(data.errors_mod_gpu_io_kernel),
        'Số dòng trong bộ đệm có thể lặp lại ở mẫu tiếp theo.'
      ];
      details.append(element('p', info.join('\n'), 'detail'));
    }
    details.append(element('pre', item.line));
    entries.append(details);
  }
  byId('more').hidden = filtered.length <= limit;
}

function renderFeatures(data) {
  function state(key, yes, no) {
    return { yes, no }[data[key]] || 'Chưa đọc được trạng thái';
  }
  const rows = [
    ['BBG', 'Baseband Guard', state('bbg_lsm', 'Có trong danh sách LSM', 'Không thấy trong danh sách LSM')],
    ['KSU_SUSFS', 'SUSFS', 'Chỉ đọc cấu hình kernel'],
    ['TCP_CONG_BBR', 'TCP BBR', state('bbr_available', 'Có sẵn', 'Chưa có sẵn') + ' · TCP mặc định ' + value(data.tcp_default)],
    ['ZRAM', 'ZRAM', state('zram_swap', 'Đang dùng làm swap', 'Chưa dùng làm swap')],
    ['NTSYNC', 'NTSync', state('ntsync_dev', 'Có thiết bị /dev/ntsync', 'Chưa thấy /dev/ntsync')],
    ['WIREGUARD', 'WireGuard', state('wg_module', 'Có trong /sys/module', 'Chưa thấy trong /sys/module')],
    ['MODVERSIONS', 'Phiên bản module', 'Kiểm tra CRC khi nạp module']
  ];
  for (const name of ['CIFS', 'F2FS', 'EROFS', 'EXFAT']) {
    const key = name === 'CIFS' ? name : name + '_FS';
    rows.push([key, name, state('fs_' + name.toLowerCase(), 'Đã đăng ký hệ tệp', 'Chưa đăng ký hệ tệp')]);
  }
  byId('features').replaceChildren(...rows.map(([key, name, status]) => {
    const row = document.createElement('div');
    row.className = 'feature';
    const description = document.createElement('div');
    description.append(element('strong', name), element('p', status));
    const flag = data['CONFIG_' + key];
    const label = { y: 'Tích hợp', m: 'Dạng module', n: 'Tắt' }[flag] || 'Chưa rõ';
    row.append(description, element('span', label, flag === 'y' ? 'badge positive' : 'badge'));
    return row;
  }));
}

async function refresh() {
  const button = byId('refresh');
  if (button.disabled) return;
  button.disabled = true;
  button.textContent = 'Đang đọc…';
  const message = byId('message');
  try {
    const [kernel, features, ...logs] = (await readReport()).trim().split(/\r?\n/);
    if (!features || !features.includes('bbg_lsm=')) throw new Error('Thiếu kết quả kiểm tra. Hãy kiểm tra phiên bản module.');
    byId('kernel').textContent = kernel;
    records = logs.map(parseLog).filter(Boolean);
    const latestBoot = records.map(item => item.type).lastIndexOf('BOOT');
    samples = records.slice(latestBoot + 1).filter(item => item.type === 'SAMPLE');
    const latest = samples.at(-1);
    message.textContent = latest ? 'Mẫu gần nhất · ' + latest.time : 'Đang chờ mẫu đầu tiên sau khi khởi động.';
    message.className = '';
    if (latest?.warnings.length) {
      message.textContent += ' · ' + latest.warnings.join(' · ');
      message.className = 'warning';
    }
    renderRating(records[latestBoot]);
    renderSummary();
    renderLogs();
    renderFeatures(fields(features));
    byId('checkedAt').textContent = 'Đã kiểm tra lúc ' + new Date().toLocaleTimeString('vi-VN');
  } catch (error) {
    byId('rating').hidden = true;
    message.textContent = error.message;
    message.className = 'warning';
  } finally {
    button.textContent = 'Kiểm tra lại';
    button.disabled = false;
  }
}

function showChecks(open) {
  byId('showChecks').setAttribute('aria-pressed', String(open));
  byId('showLog').setAttribute('aria-pressed', String(!open));
  byId('checks').hidden = !open;
  byId('logs').hidden = open;
}

byId('showChecks').onclick = () => showChecks(true);
byId('showLog').onclick = () => showChecks(false);
byId('metric').onchange = drawChart;
byId('filter').onchange = () => { limit = 20; renderLogs(); };
byId('more').onclick = () => { limit += 20; renderLogs(); };
byId('refresh').onclick = refresh;
window.addEventListener('resize', drawChart);
refresh();
