/*
 * scs-toy-adapter — B站 Toy 容器适配（横向沉浸 + 容器尺寸变化）。
 *
 * 只在检测到 Toy 容器注入的全局对象（toy / BiliToySDK）时生效；
 * 在普通浏览器、自托管静态站、桌面运行时完全空转，不改变原有行为。
 *
 * 做三件事：
 *   1) setContainerMode({ orientation: 'landscape', immersive: true })：让 Toy 容器横屏沉浸；
 *   2) onContainerChange：容器尺寸/朝向变化后补发一次 window resize；
 *   3) 把容器状态留在 window.__scsToy，便于排查。
 */
(function () {
  'use strict';

  var state = { toy: false, mode: 'idle', container: null, initial: null };
  window.__scsToy = state;

  function getToy() {
    var candidates = [window.toy, window.BiliToySDK, window.biliToy];
    for (var i = 0; i < candidates.length; i++) {
      if (candidates[i] && typeof candidates[i] === 'object') return candidates[i];
    }
    return null;
  }

  function applyLandscape(toy) {
    if (state.mode !== 'idle') return;
    try {
      if (typeof toy.setContainerMode !== 'function') {
        state.mode = 'no-api';
        return;
      }
      var p = toy.setContainerMode({ orientation: 'landscape', immersive: true });
      state.mode = 'requested';
      if (p && typeof p.then === 'function') {
        p.then(function () { state.mode = 'landscape-immersive'; },
               function () { state.mode = 'rejected'; });
      }
    } catch (e) {
      state.mode = 'error';
    }
  }

  function bind(toy) {
    state.toy = true;
    applyLandscape(toy);
    try {
      if (typeof toy.getContainerState === 'function') state.initial = toy.getContainerState();
    } catch (e) { /* 老版本 SDK 没有这个接口 */ }
    try {
      if (typeof toy.onContainerChange === 'function') {
        toy.onContainerChange(function (s) {
          state.container = s;
          // canvas_resize_policy = 2，Godot 会跟随 window 尺寸重排，补发 resize 即可。
          window.dispatchEvent(new Event('resize'));
        });
      }
    } catch (e) { /* 忽略：没有容器事件不影响游戏 */ }
  }

  function boot() {
    var toy = getToy();
    if (!toy) return false;
    bind(toy);
    return true;
  }

  // SDK 可能晚于页面脚本注入，最多轮询 4 秒。
  if (!boot()) {
    var tries = 0;
    var timer = setInterval(function () {
      tries += 1;
      if (boot() || tries >= 40) clearInterval(timer);
    }, 100);
  }
}());
