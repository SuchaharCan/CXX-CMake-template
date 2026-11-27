/*
 * 默认展开 Doxygen 左侧导航树。
 *
 * Doxygen 会根据当前页面只展开选中节点。这里轮询新生成的折叠箭头，
 * 每个节点只触发一次展开，后续仍允许用户手动折叠。
 */
(function () {
  "use strict";

  function startExpanding() {
    const deadline = Date.now() + 30000;
    const expandedToggles = new WeakSet();

    const timer = window.setInterval(function () {
      const root = document.getElementById("nav-tree-contents");
      if (root) {
        root.querySelectorAll(".arrowhead.closed").forEach(function (arrow) {
          const toggle = arrow.closest("a");
          if (!toggle || expandedToggles.has(toggle)) {
            return;
          }
          expandedToggles.add(toggle);
          toggle.click();
        });
      }

      if (Date.now() >= deadline) {
        window.clearInterval(timer);
      }
    }, 100);
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", function () {
      window.setTimeout(startExpanding, 0);
    }, { once: true });
  } else {
    window.setTimeout(startExpanding, 0);
  }
})();
