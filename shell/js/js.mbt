// T005 APO JS 宿主绑定层。
//
// 设计说明（相对 plan.md 的「assets/idb_glue.js 独立胶水文件」的实现取舍）：
// JS 胶水以 extern "js" 的 `#|` 内联字符串直接编译进 bundle —— 单文件交付、
// 无 <script> 加载顺序问题、proton 桌面封装（R7）无需额外静态资源；
// 胶水总量与原计划一致（约 60 行 IndexedDB 封装）。
//
// IndexedDB 同步镜像策略（R4「异步桥接」的具体形态）：
// - idb_open：打开 DB、建 5 个命名空间 object store（registry/tasks/audit/
//   sessions/config，与 core/types 的 NS_* 常量一一对应），全量载入内存镜像
//   后回调 on_ready；indexedDB 不可用（Node 测试环境）时降级纯内存镜像并立即回调。
// - idb_load / idb_list / idb_count：同步读内存镜像。
// - idb_save / idb_delete：同步写内存镜像 + 异步落盘（fire-and-forget 事务）。
// 由此同步 StoragePort 契约可直连异步 IndexedDB；页面重开时先 idb_open 等镜像
// 就绪再构造引擎（SC-007 恢复路径）。

///|
/// 引擎时钟源：宿主墙钟毫秒。BigInt() 以符合 js 后端 Int64 表示。
pub extern "js" fn now_ms() -> Int64 =
  #| () => BigInt(Date.now())

///|
/// 当前页面起源（T060 诊断用）：桌面壳是 `https://proton.localhost`，
/// Pages 上是站点自身起源。诊断文案要说「把你这个起源加进白名单」，
/// 写死任何一个都会在另一个宿主上说错话。
pub extern "js" fn page_origin() -> String =
  #| () => {
  #|   try { return String(location.origin); } catch (e) { return "(未知起源)"; }
  #| }

///|
/// 读 URL 查询参数里的正整数（T065 诊断开关专用）。
///
/// 为什么需要它：`?hb=<秒>` 早就用同一套办法把心跳阈值调小，用来在几秒内演示
/// 「全员离线」；「预取超时之后不再进同步通道」这件事同样要能低成本复现——
/// 否则验一次得真等 240 秒。它只改一个数字，不改任何判定逻辑，解析不出就回退默认值，
/// 所以拿它当「造假绿」的后门不成立：超时之后走的是真实代码路径。
pub extern "js" fn query_int(name : String, fallback : Int32) -> Int32 =
  #| (name, fallback) => {
  #|   try {
  #|     const raw = new URLSearchParams(location.search).get(name);
  #|     if (raw === null) { return fallback; }
  #|     const n = parseInt(raw, 10);
  #|     return Number.isFinite(n) && n > 0 ? n : fallback;
  #|   } catch (e) { return fallback; }
  #| }

///|
/// 非流式 HTTP POST（LLM 客户端专用）。headers_json 为 JSON 对象字符串；
/// on_done(ok, body)：ok 为响应状态 2xx，body 为响应文本；网络错误回调 (false, "")。
pub extern "js" fn fetch_post_json(
  url : String,
  headers_json : String,
  body : String,
  on_done : (Bool, String) -> Unit,
) -> Unit =
  #| (url, headersJson, body, onDone) => {
  #|   fetch(url, { method: "POST", headers: JSON.parse(headersJson), body: body })
  #|     .then(r => r.text().then(t => onDone(r.ok, t)))
  #|     .catch(() => onDone(false, ""))
  #| }

///|
/// 非流式 HTTP POST（文本端点变体，同形契约）。
pub extern "js" fn fetch_post_text(
  url : String,
  headers_json : String,
  body : String,
  on_done : (Bool, String) -> Unit,
) -> Unit =
  #| (url, headersJson, body, onDone) => {
  #|   fetch(url, { method: "POST", headers: JSON.parse(headersJson), body: body })
  #|     .then(r => r.text().then(t => onDone(r.ok, t)))
  #|     .catch(() => onDone(false, ""))
  #| }

///|
/// 探一次跨源可达性（异步，带超时），把结果记到 `globalThis.__apoNetProbe`。
///
/// 为什么要探：Chromium 的 Local Network Access 检查会拦「非 loopback 页面 →
/// loopback 目标」的请求。在带 UI 的浏览器里它会弹授权框，在 CEF 桌面壳里没人能
/// 点确认，请求就**永远悬停**——而引擎侧是同步 XHR，悬停等于整个渲染进程卡死。
/// 这里在启动时先异步探一次（3s 超时），把「不可达」提前标记出来，让同步调用直接
/// 快速失败并降级到规则模式，而不是把界面挂住。
///
/// 判定只看「有没有拿到 HTTP 响应」：403/405 也算可达（那是配置问题，会快速失败），
/// 只有网络层异常/被拦才算不可达。
pub extern "js" fn probe_network(url : String, timeout_ms : Int32) -> Unit =
  #| (url, timeoutMs) => {
  #|   globalThis.__apoNetProbe = 0;
  #|   const ctrl = new AbortController();
  #|   const timer = setTimeout(() => ctrl.abort(), timeoutMs);
  #|   fetch(url, { method: "GET", signal: ctrl.signal })
  #|     .then(() => { globalThis.__apoNetProbe = 1; })
  #|     .catch(() => { globalThis.__apoNetProbe = 2; })
  #|     .finally(() => clearTimeout(timer));
  #| }

///|
/// 探针自愈（T039）：首次探测判定不可达（`__apoNetProbe === 2`）后，按退避反复重探，
/// 一旦拿到响应就把标记改回 1，同步/异步请求随即恢复可用，不需要用户刷新页面。
///
/// 为什么必须做：探针只在 bootstrap 跑一次，而「服务没起就把页面开着」是最常见的
/// 使用顺序错误（桌面端先开壳、再起 Ollama 更是常态）。不做自愈，这个顺序错误的表现
/// 是「任务退化成规则解析、能力标签变成任务全文」，用户完全看不出是网络探针在挡。
///
/// 退避策略：3s 起，逐次翻倍，封顶 24s——本地端点重试成本可忽略，但也不必每 3 秒
/// 撞一次已经确定不通的目标。命中后立即停止。
pub extern "js" fn probe_network_watch(
  url : String,
  timeout_ms : Int32,
  first_delay_ms : Int32,
  max_delay_ms : Int32,
) -> Unit =
  #| (url, timeoutMs, firstDelayMs, maxDelayMs) => {
  #|   if (globalThis.__apoNetWatch) { return; }
  #|   globalThis.__apoNetWatch = true;
  #|   let delay = firstDelayMs;
  #|   const tick = () => {
  #|     if (globalThis.__apoNetProbe === 1) { globalThis.__apoNetWatch = false; return; }
  #|     globalThis.__apoNetRetries = (globalThis.__apoNetRetries || 0) + 1;
  #|     const ctrl = new AbortController();
  #|     const timer = setTimeout(() => ctrl.abort(), timeoutMs);
  #|     fetch(url, { method: "GET", signal: ctrl.signal })
  #|       .then(() => { globalThis.__apoNetProbe = 1; globalThis.__apoNetWatch = false; })
  #|       .catch(() => { globalThis.__apoNetProbe = 2; delay = Math.min(delay * 2, maxDelayMs); })
  #|       .finally(() => {
  #|         clearTimeout(timer);
  #|         if (globalThis.__apoNetProbe !== 1) { setTimeout(tick, delay); }
  #|       });
  #|   };
  #|   setTimeout(tick, firstDelayMs);
  #| }

///|
/// 立刻补探一次（T039）：给「用户此刻正在发请求但被探针短路」这个场景用。
///
/// 与 `probe_network` 的区别：**不把标记重置为 0**。重置会让并发的同步 XHR 通过守卫，
/// 在 CEF 里可能撞上 LNA 悬停把界面挂死；这里只在后台悄悄探一次，成功就翻成 1。
pub extern "js" fn probe_network_kick(url : String, timeout_ms : Int32) -> Unit =
  #| (url, timeoutMs) => {
  #|   if (globalThis.__apoNetProbe === 1) { return; }
  #|   const ctrl = new AbortController();
  #|   const timer = setTimeout(() => ctrl.abort(), timeoutMs);
  #|   fetch(url, { method: "GET", signal: ctrl.signal })
  #|     .then(() => { globalThis.__apoNetProbe = 1; globalThis.__apoNetWatch = false; })
  #|     .catch(() => { globalThis.__apoNetProbe = 2; })
  #|     .finally(() => clearTimeout(timer));
  #| }

///|
/// 同步 HTTP POST（引擎侧 LLM 适配器专用）。
///
/// 为什么是同步：`@llm.HttpTransport::post_json` 是同步契约（引擎整体同步推进），
/// 而 fetch 只有异步接口。这里用同步 XMLHttpRequest 桥接，代价是请求期间阻塞
/// 主线程——V1 单用户本地演示可接受（本地 qwen3:8b 实测 4–5s/次）；等引擎侧
/// 支持异步适配器后应替换为 fetch（记录在 TESTING.md/报告「诚实边界」）。
///
/// 前置守卫：若启动探测已判定跨源不可达（`__apoNetProbe === 2`），直接返回失败，
/// 不发起同步请求——否则在 CEF 里会被 LNA 悬停，界面表现为永久卡死。
/// 返回 (ok, body)：ok 为 2xx；网络错误返回 (false, "")。
/// 返回单字符串而不是元组：MoonBit→JS 的元组桥接在本宿主里解构不出来（实测拿到
/// undefined，导致降级链误判端点不可用），改用以换行分段的自描述文本：
/// 首行 "1"/"0" 表示成败，其余为响应体或失败原因。
pub extern "js" fn http_post_json_sync(
  url : String,
  headers_json : String,
  body : String,
) -> String =
  #| (url, headersJson, body) => {
  #|   if (globalThis.__apoNetProbe === 2) {
  #|     return "0\n跨源请求被浏览器拦截（Local Network Access），已跳过同步请求";
  #|   }
  #|   try {
  #|     const xhr = new XMLHttpRequest();
  #|     xhr.open("POST", url, false);
  #|     const headers = JSON.parse(headersJson);
  #|     for (const k of Object.keys(headers)) { xhr.setRequestHeader(k, headers[k]); }
  #|     xhr.send(body);
  #|     const ok = xhr.status >= 200 && xhr.status < 300;
  #|     if (ok) { return "1\n" + (xhr.responseText || ""); }
  #|     return "0\nHTTP " + xhr.status + " " + (xhr.responseText || "");
  #|   } catch (e) {
  #|     return "0\n" + String(e);
  #|   }
  #| }

///|
/// 预取链路的计数（T039 诊断）：req 发出 / ok 成功 / err 失败 / ready 回到 update。
///
/// 为什么留这个：`-All` 偶发「任务已受理」整行不见——可能是请求失败，也可能是
/// 异步回调里的消息没有回到 update。只能靠计数分清是哪一环，猜没用。
pub extern "js" fn prefetch_stat(kind : String) -> Unit =
  #| (kind) => {
  #|   const key = "apoPrefetchStat";
  #|   let s = { req: 0, ok: 0, err: 0, ready: 0 };
  #|   try { const raw = sessionStorage.getItem(key); if (raw) { s = JSON.parse(raw); } } catch (e) {}
  #|   s[kind] = (s[kind] || 0) + 1;
  #|   try { sessionStorage.setItem(key, JSON.stringify(s)); } catch (e) {}
  #|   globalThis.__apoPrefetchStat = s;
  #| }

///|
/// 异步 HTTP POST（T038 预取专用）：fetch + 双回调 + 超时中止，不占主线程。
///
/// 为什么另开一个入口而不是改 `http_post_json_sync`：同步那条是引擎的同步契约
/// 在用（契约没变），这条只服务「进引擎之前」的预取。两个回调而不是「ok+body」
/// 单字符串：跨语言边界上少一次字符串拆包，也就少一处错。
///
/// **为什么不看探针标记**（T039 修正）：`__apoNetProbe === 2` 是给同步 XHR 用的
/// 保险丝（那里被 LNA 悬停就是整个界面卡死）。异步 fetch 有 `AbortController` 兜底，
/// 不会悬死；若也吃这个旧标记，就会出现「服务已经起来了，页面还按不可达处理」的怪状态。
/// 所以这条照发，成功时顺手把标记与自愈循环都翻正。
/// **T063：等待要看得见**。慢不等于死——但一个没有反馈的 200 秒，用户只会以为点漏了。
/// 所以多挂一个 `on_tick(elapsed_sec)`：每 15 秒报一次已等多久，预取一结束就停。
/// 有了它，超时就可以给到「覆盖真实冷启动」的量级（本机 8B 187s），而不是给一个
/// 只够小模型的短值、然后把大模型推回同步通道去冻界面。
pub extern "js" fn fetch_post_json_async(
  url : String,
  headers_json : String,
  body : String,
  timeout_ms : Int32,
  on_ok : (String) -> Unit,
  on_err : (String) -> Unit,
  on_tick : (Int32) -> Unit,
) -> Unit =
  #| (url, headersJson, body, timeoutMs, onOk, onErr, onTick) => {
  #|   let settled = false;
  #|   let guard = null;
  #|   let timer = null;
  #|   let ticker = null;
  #|   let timedOut = false;
  #|   let startedAt = Date.now();
  #|   const finish = (fn, arg) => {
  #|     if (settled) { return; }
  #|     settled = true;
  #|     if (timer) { clearTimeout(timer); }
  #|     if (guard) { clearTimeout(guard); }
  #|     if (ticker) { clearInterval(ticker); }
  #|     fn(arg);
  #|   };
  #|   try {
  #|     const headers = JSON.parse(headersJson);
  #|     const ctrl = new AbortController();
  #|     ticker = setInterval(() => {
  #|       if (settled) { return; }
  #|       try { onTick(Math.round((Date.now() - startedAt) / 1000)); } catch (e) {}
  #|     }, 15000);
  #|     timer = setTimeout(() => { timedOut = true; try { ctrl.abort(); } catch (e) {} }, timeoutMs);
  #|     guard = setTimeout(() => finish(onErr, "预取超时：请求未在限定时间内结束"), timeoutMs + 2000);
  #|     fetch(url, { method: "POST", headers, body, signal: ctrl.signal })
  #|       .then(r => r.text().then(t => {
  #|         if (r.status >= 200 && r.status < 300) {
  #|           globalThis.__apoNetProbe = 1;
  #|           globalThis.__apoNetWatch = false;
  #|           finish(onOk, t);
  #|         } else { finish(onErr, "HTTP " + r.status + " " + t); }
  #|       }))
  #|       .catch(e => finish(onErr, timedOut
  #|         ? "预取超时：请求未在限定时间内结束"
  #|         : String(e)));
  #|   } catch (e) {
  #|     finish(onErr, String(e));
  #|   }
  #| }

///|
/// 注入页面样式（把 MoonBit 侧的 app_css 作为唯一真值源，避免与静态文件分叉）。
/// 重复调用会替换同名 style 标签内容。
pub extern "js" fn inject_style(id : String, css : String) -> Unit =
  #| (id, css) => {
  #|   let el = document.getElementById(id);
  #|   if (!el) {
  #|     el = document.createElement("style");
  #|     el.id = id;
  #|     document.head.appendChild(el);
  #|   }
  #|   el.textContent = css;
  #| }

///|
/// 打开 IndexedDB（库名 apo-orchestrator v1）并将五个命名空间全量载入内存
/// 镜像后回调 on_ready；重复调用幂等（已打开则直接回调）。
pub extern "js" fn idb_open(on_ready : () -> Unit) -> Unit =
  #| (onReady) => {
  #|   const S = globalThis.__apoIdb || (globalThis.__apoIdb = {
  #|     mirror: new Map(),
  #|     db: null,
  #|     stores: ["registry", "tasks", "audit", "sessions", "config"],
  #|   });
  #|   if (S.db !== null) { onReady(); return; }
  #|   try {
  #|     const req = indexedDB.open("apo-orchestrator", 1);
  #|     req.onupgradeneeded = () => {
  #|       for (const ns of S.stores) {
  #|         if (!req.result.objectStoreNames.contains(ns)) {
  #|           req.result.createObjectStore(ns);
  #|         }
  #|       }
  #|     };
  #|     req.onsuccess = () => {
  #|       S.db = req.result;
  #|       let pending = S.stores.length;
  #|       for (const ns of S.stores) {
  #|         const tx = S.db.transaction(ns, "readonly");
  #|         const store = tx.objectStore(ns);
  #|         const keysRq = store.getAllKeys();
  #|         const valsRq = store.getAll();
  #|         const done = () => {
  #|           keysRq.result.forEach((k, i) => {
  #|             S.mirror.set(ns + "\u0000" + k, valsRq.result[i]);
  #|           });
  #|           if (--pending === 0) { onReady(); }
  #|         };
  #|         tx.oncomplete = done;
  #|         tx.onabort = () => { if (--pending === 0) { onReady(); } };
  #|       }
  #|     };
  #|     req.onerror = () => onReady();
  #|   } catch (e) {
  #|     onReady();
  #|   }
  #| }

///|
/// 同步读镜像：返回 key 的 JSON 序列化字符串；不存在返回 ""。
pub extern "js" fn idb_load(ns : String, key : String) -> String =
  #| (ns, key) => {
  #|   const S = globalThis.__apoIdb || (globalThis.__apoIdb = {
  #|     mirror: new Map(),
  #|     db: null,
  #|     stores: ["registry", "tasks", "audit", "sessions", "config"],
  #|   });
  #|   const v = S.mirror.get(ns + "\u0000" + key);
  #|   return v === undefined ? "" : JSON.stringify(v);
  #| }

///|
/// 同步写镜像 + 异步落盘（fire-and-forget put 事务）。
pub extern "js" fn idb_save(
  ns : String,
  key : String,
  value_json : String,
) -> Unit =
  #| (ns, key, valueJson) => {
  #|   const S = globalThis.__apoIdb || (globalThis.__apoIdb = {
  #|     mirror: new Map(),
  #|     db: null,
  #|     stores: ["registry", "tasks", "audit", "sessions", "config"],
  #|   });
  #|   const v = JSON.parse(valueJson);
  #|   S.mirror.set(ns + "\u0000" + key, v);
  #|   if (S.db !== null) {
  #|     try { S.db.transaction(ns, "readwrite").objectStore(ns).put(v, key); } catch (e) {}
  #|   }
  #| }

///|
/// 同步删镜像 + 异步落盘（fire-and-forget delete 事务）。
pub extern "js" fn idb_delete(ns : String, key : String) -> Unit =
  #| (ns, key) => {
  #|   const S = globalThis.__apoIdb || (globalThis.__apoIdb = {
  #|     mirror: new Map(),
  #|     db: null,
  #|     stores: ["registry", "tasks", "audit", "sessions", "config"],
  #|   });
  #|   S.mirror.delete(ns + "\u0000" + key);
  #|   if (S.db !== null) {
  #|     try { S.db.transaction(ns, "readwrite").objectStore(ns).delete(key); } catch (e) {}
  #|   }
  #| }

///|
/// 同步列镜像：返回命名空间下 { key: value } 的 JSON 对象字符串。
pub extern "js" fn idb_list(ns : String) -> String =
  #| (ns) => {
  #|   const S = globalThis.__apoIdb || (globalThis.__apoIdb = {
  #|     mirror: new Map(),
  #|     db: null,
  #|     stores: ["registry", "tasks", "audit", "sessions", "config"],
  #|   });
  #|   const obj = {};
  #|   const prefix = ns + "\u0000";
  #|   for (const entry of S.mirror) {
  #|     if (entry[0].startsWith(prefix)) { obj[entry[0].slice(prefix.length)] = entry[1]; }
  #|   }
  #|   return JSON.stringify(obj);
  #| }

///|
/// 同步计数：命名空间下的镜像条目数。
pub extern "js" fn idb_count(ns : String) -> Int32 =
  #| (ns) => {
  #|   const S = globalThis.__apoIdb || (globalThis.__apoIdb = {
  #|     mirror: new Map(),
  #|     db: null,
  #|     stores: ["registry", "tasks", "audit", "sessions", "config"],
  #|   });
  #|   let n = 0;
  #|   const prefix = ns + "\u0000";
  #|   for (const k of S.mirror.keys()) {
  #|     if (k.startsWith(prefix)) { n++; }
  #|   }
  #|   return n;
  #| }

///|
/// IndexedDB 存储端口实现：经 JS 内存镜像桥接同步 StoragePort 契约。
/// 页面加载时先 idb_open 等镜像就绪，再 new() 构造并交给引擎。
pub struct IdbStorage {}

///|
/// 构造 IndexedDB 存储端口（镜像就绪后调用；内部无状态，镜像位于宿主胶水）。
pub fn IdbStorage::new() -> IdbStorage {
  IdbStorage::{ }
}

///|
pub impl @types.StoragePort for IdbStorage with fn load(_self, ns, key) {
  let s = idb_load(ns, key)
  if s == "" {
    None
  } else {
    Some(@json.parse(s)) catch {
      _ => None
    }
  }
}

///|
pub impl @types.StoragePort for IdbStorage with fn save(_self, ns, key, value) {
  idb_save(ns, key, value.stringify())
}

///|
pub impl @types.StoragePort for IdbStorage with fn delete(_self, ns, key) {
  idb_delete(ns, key)
}

///|
pub impl @types.StoragePort for IdbStorage with fn list(_self, ns) {
  let parsed = @json.parse(idb_list(ns)) catch { _ => Json::null() }
  match parsed {
    Json::Object(m) => m.to_array()
    _ => []
  }
}

///|
pub impl @types.StoragePort for IdbStorage with fn count(_self, ns) {
  idb_count(ns)
}

///|
/// 调试输出（浏览器 console.error）：仅在装配层诊断时使用。
pub extern "js" fn console_error(msg : String) -> Unit =
  #| (msg) => { console.error(msg); }

///|
/// 心跳阈值覆盖：读 `?hb=<秒>`（验收用，把「等一分钟」压到几秒）。
///
/// 返回 0 表示未指定，引擎用默认 60s。
pub extern "js" fn hb_timeout_sec() -> Int32 =
  #| () => {
  #|   try {
  #|     const v = Number(new URLSearchParams(location.search).get("hb"));
  #|     return Number.isFinite(v) && v > 0 ? Math.round(v) : 0;
  #|   } catch (_) {
  #|     return 0;
  #|   }
  #| }

///|
/// 演示开关：读页面地址上的 `?demo=`（如 `?demo=timeout`、`?demo=conflict`）。
///
/// 为什么放在 URL 而不是命令表里：Timeout / Conflict 是示例 Agent 的**行为注入**，
/// 属装配层能力，不是用户可用的业务命令。加进命令表会污染 16 条斜杠命令的契约，
/// 也会让「用户能命令一个 Agent 假装超时」变成产品语义。URL 参数天然是「我这次
/// 打开页面就是想看这条路径」，关掉页面即失效。
///
/// 无参数返回空串；参数非法由调用方兜底成 Normal，不在这里抛错。
pub extern "js" fn demo_mode() -> String =
  #| () => {
  #|   try {
  #|     const v = new URLSearchParams(location.search).get("demo");
  #|     return v ? String(v).trim().toLowerCase() : "";
  #|   } catch (_) {
  #|     return "";
  #|   }
  #| }
