/*
 * native.js —— 跑在 App 的 WKWebView 里
 * 只做小事：补老内核缺的方法、预置配置、隐藏联网搜索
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

  // 在设置弹窗的左侧导航里加一个「模型」入口，点了通知原生弹模型管理
  function injectModelRow() {
    var dlg = document.querySelector('[role="dialog"]');
    if (!dlg || dlg.querySelector('#ds-model-row')) return;
    var nav = dlg.querySelector('[class*="navigation"]');
    if (!nav) return;
    var b = document.createElement('button');
    b.id = 'ds-model-row';
    b.type = 'button';
    b.textContent = '模型';
    var first = nav.querySelector('button');
    if (first && first.className) b.className = first.className;
    b.addEventListener('click', function () {
      if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.models) {
        window.webkit.messageHandlers.models.postMessage({});
      }
    });
    nav.appendChild(b);
  }

  function tidy() {
    injectModelRow();
    // 离线环境，联网搜索没意义，隐藏入口
    [].slice.call(document.querySelectorAll('[aria-label="智能搜索"],[aria-label="联网搜索"]')).forEach(function (el) {
      el.style.display = 'none';
    });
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
