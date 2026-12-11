/*
 * native.js —— 跑在 App 的 WKWebView 里
 * 1) 补老内核缺的数组方法
 * 2) 预置配置
 * 3) 把设置里的「自定义供应商」换成模型选择 + 一行小字
 */
(function () {
  'use strict';

  if (!Array.prototype.toReversed) {
    Array.prototype.toReversed = function () { return this.slice().reverse(); };
  }
  if (!Array.prototype.toSorted) {
    Array.prototype.toSorted = function (cmp) { return this.slice().sort(cmp); };
  }
  if (!Array.prototype.toSpliced) {
    Array.prototype.toSpliced = function (start, count) {
      var copy = this.slice();
      var rest = Array.prototype.slice.call(arguments, 2);
      copy.splice.apply(copy, [start, count].concat(rest));
      return copy;
    };
  }
  if (!Array.prototype.with) {
    Array.prototype.with = function (i, v) {
      var copy = this.slice();
      copy[i] = v;
      return copy;
    };
  }

  try {
    if (!localStorage.getItem('chat-demo:api-key')) {
      localStorage.setItem('chat-demo:api-key', 'local');
    }
    if (!localStorage.getItem('chat-demo:location')) {
      localStorage.setItem('chat-demo:location', 'http://127.0.0.1:8788/v1');
    }
  } catch (e) {}

  var MODELS = [
    { id: 'qwen2.5-0.5b', name: 'Qwen2.5 0.5B', desc: '轻量 · 老机型推荐 · 约 400 MB' },
    { id: 'r1-1.5b', name: 'DeepSeek R1 1.5B', desc: '纯文本 · 会思考 · 约 1.1 GB' },
    { id: 'qwen3vl-2b', name: 'Qwen3-VL 2B', desc: '带识图 · 会思考 · 约 1.3 GB' }
  ];

  function native(action, extra) {
    try {
      if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.models) {
        window.webkit.messageHandlers.models.postMessage(Object.assign({ action: action }, extra || {}));
        return true;
      }
    } catch (e) {}
    return false;
  }

  // 原生切换成功后调这个，网页再更新勾选
  window.__dsSetModel = function (id) {
    try { localStorage.setItem('ds:model', id); } catch (e) {}
    var old = document.getElementById('ds-model-section');
    if (old) old.remove();
    renderModels(true);
  };

  function currentModel() {
    try { return localStorage.getItem('ds:model') || 'r1-1.5b'; } catch (e) { return 'r1-1.5b'; }
  }

  function buildModelSection() {
    var wrap = document.createElement('div');
    wrap.id = 'ds-model-section';
    wrap.style.cssText = 'padding:2px 0 18px;';

    var title = document.createElement('div');
    title.textContent = '模型';
    title.style.cssText = 'font-size:12px;color:#98A1AD;letter-spacing:.4px;margin-bottom:10px;';
    wrap.appendChild(title);

    MODELS.forEach(function (m) {
      var on = currentModel() === m.id;
      var row = document.createElement('div');
      row.style.cssText =
        'display:flex;gap:10px;align-items:flex-start;padding:12px 14px;margin-bottom:8px;' +
        'border:1px solid ' + (on ? '#C9D4FF' : '#E8EBF0') + ';border-radius:12px;background:' +
        (on ? '#F7F9FF' : '#fff') + ';cursor:pointer;';

      var dot = document.createElement('div');
      dot.style.cssText =
        'width:16px;height:16px;border-radius:8px;margin-top:2px;flex:0 0 auto;box-sizing:border-box;' +
        (on ? 'border:5px solid #4D6BFE;' : 'border:1px solid #C7CDD8;');

      var txt = document.createElement('div');
      txt.innerHTML =
        '<div style="font-size:14px;color:#1F2328;font-weight:500;line-height:1.3">' + m.name +
        (m.id === 'qwen3vl-2b'
          ? '<span style="font-size:10px;font-weight:600;color:#4D6BFE;background:#EDF1FF;border-radius:5px;padding:1px 5px;margin-left:6px;vertical-align:1px">识图</span>'
          : '') +
        '</div><div style="font-size:12px;color:#98A1AD;margin-top:3px">' + m.desc + '</div>';

      row.appendChild(dot);
      row.appendChild(txt);
      row.onclick = function () {
        // 先不改勾选，等原生确认真的切过去了再改
        native('select', { id: m.id });
      };
      wrap.appendChild(row);
    });

    var small = document.createElement('div');
    small.style.cssText = 'font-size:12px;color:#98A1AD;margin-top:2px;';
    small.innerHTML = '想用自己的模型或供应商？<span id="ds-custom" style="color:#4D6BFE;cursor:pointer">点这里</span>';
    small.querySelector('#ds-custom').onclick = function () {
      if (!native('custom')) {
        alert('真机上这里会打开「自定义模型地址」页');
      }
    };
    wrap.appendChild(small);

    return wrap;
  }

  // 设置弹窗是两栏：左边导航、右边内容。模型要插到右边内容区的顶部
  function contentPanel() {
    var dlg = document.querySelector('[role="dialog"]');
    if (!dlg) return null;
    var main = dlg.querySelector('[class*="dialogMain"]') || dlg.querySelector('[class*="main-"]');
    if (!main) return null;
    var nav = main.querySelector('[class*="navigation"]');
    var panel = nav && nav.nextElementSibling ? nav.nextElementSibling : main;
    return panel;
  }

  function activeTab() {
    var dlg = document.querySelector('[role="dialog"]');
    if (!dlg) return '';
    var act = dlg.querySelector('[class*="navItemActive"]');
    return act ? (act.textContent || '').trim() : '';
  }

  function renderModels(force) {
    var host = contentPanel();
    if (!host) return;

    // 只在「数据管理」这一页显示
    if (activeTab() !== '数据管理') {
      var stale = document.getElementById('ds-model-section');
      if (stale) stale.remove();
      return;
    }

    var old = host.querySelector('#ds-model-section');
    if (old && !force) return;
    if (old) old.remove();
    host.insertBefore(buildModelSection(), host.firstChild);
  }

  function hideProviderBlock() {
    var dlg = document.querySelector('[role="dialog"]');
    if (!dlg) return;
    [].slice.call(dlg.querySelectorAll('*')).forEach(function (el) {
      if (el.children.length !== 0) return;
      if ((el.textContent || '').trim() !== '输入 API Key 开始使用') return;
      var node = el, target = null;
      for (var i = 0; i < 6 && node && node !== dlg; i++) {
        if (/导入历史对话/.test(node.textContent || '')) break;
        target = node;
        node = node.parentElement;
      }
      if (target) target.style.display = 'none';
    });
  }

  function renameVoiceOption() {
    // 音色下拉里的「无」选项，本地模式用系统默认音色
    [].slice.call(document.querySelectorAll('option,span,div,li')).forEach(function (el) {
      if (el.childElementCount !== 0) return;
      if ((el.textContent || '').trim() === '未找到系统语音') {
        el.textContent = '系统默认语音';
      }
    });
  }

  function tidy() {
    renameVoiceOption();
    hideProviderBlock();
    renderModels(false);

    // 本地模式没有联网能力，搜索开关去掉
    [].slice.call(document.querySelectorAll('[aria-label="智能搜索"],[aria-label="联网搜索"]')).forEach(function (el) {
      el.style.display = 'none';
    });

    // 语音输入和朗读都接系统能力（SFSpeechRecognizer / AVSpeechSynthesizer），入口保留
  }

  function start() {
    tidy();
    try {
      new MutationObserver(tidy).observe(document.documentElement, { childList: true, subtree: true });
    } catch (e) {}
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', start);
  } else {
    start();
  }
})();
