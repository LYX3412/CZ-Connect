package com.adnogpu.newclass

import android.annotation.SuppressLint
import android.content.Context
import android.view.View
import android.view.ViewGroup
import android.webkit.JavascriptInterface
import android.webkit.WebChromeClient
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import org.json.JSONObject

/**
 * Sandboxed browser for running Shiguang's community timetable adapter scripts.
 * The script only receives the bridge below; it runs on the school page the
 * user has opened and signed into. No credentials are passed to the script.
 */
class ShiguangAdapterWebViewFactory(
    private val messenger: BinaryMessenger,
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        ShiguangAdapterWebView(context, messenger, args as? Map<*, *> ?: emptyMap<Any?, Any?>())
}

private class ShiguangAdapterWebView(
    context: Context,
    messenger: BinaryMessenger,
    params: Map<*, *>,
) : PlatformView {
    private val web = WebView(context)
    private val channelName = params["channel"] as? String ?: "czconnect/shiguang_adapter"
    private val channel = MethodChannel(messenger, channelName)
    private val account = params["account"] as? String ?: ""
    private val password = params["password"] as? String ?: ""

    @SuppressLint("SetJavaScriptEnabled", "AddJavascriptInterface")
    private inner class AdapterBridge {
        @JavascriptInterface
        fun emit(payload: String) {
            web.post { channel.invokeMethod("event", payload) }
        }
    }

    init {
        web.layoutParams = ViewGroup.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.MATCH_PARENT,
        )
        web.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            databaseEnabled = true
            setSupportZoom(true)
            builtInZoomControls = true
            displayZoomControls = false
            allowFileAccess = false
            allowContentAccess = false
            mixedContentMode = WebSettings.MIXED_CONTENT_COMPATIBILITY_MODE
            userAgentString = "$userAgentString ShiguangAdapter/1.0"
        }
        web.addJavascriptInterface(AdapterBridge(), "Bridge")
        web.webChromeClient = WebChromeClient()
        web.webViewClient = object : WebViewClient() {
            override fun onPageStarted(view: WebView?, url: String?, favicon: android.graphics.Bitmap?) {
                emitStatus("pageStarted", mapOf("url" to (url ?: "")))
            }

            override fun onPageFinished(view: WebView?, url: String?) {
                emitStatus("pageFinished", mapOf("url" to (url ?: "")))
                if (account.isNotEmpty() || password.isNotEmpty()) {
                    injectCredentials(url.orEmpty())
                }
            }
        }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "runAdapter" -> {
                    val script = call.argument<String>("script").orEmpty()
                    if (script.isBlank()) {
                        result.error("script", "适配脚本为空", null)
                    } else {
                        runAdapter(script)
                        result.success(null)
                    }
                }
                "deliver" -> {
                    deliver(call.argument<String>("id").orEmpty(), call.argument<String>("valueJson") ?: "null")
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        @Suppress("DEPRECATION")
        web.loadUrl(params["url"] as? String ?: "https://jwxt.chzc.edu.cn/")
    }

    /**
     * Fill the locally saved academic account only into our school's HTTPS
     * login page. Community scripts and other schools never receive it.
     * Signing in remains an explicit, visible browser interaction.
     */
    @SuppressLint("SetJavaScriptEnabled")
    private fun injectCredentials(url: String) {
        if (!url.startsWith("https://jwxt.chzc.edu.cn/")) return
        val accountJson = JSONObject.quote(account)
        val passwordJson = JSONObject.quote(password)
        val script = """
(function(){
  if (window.__czconnectAdapterLoginFill) return;
  window.__czconnectAdapterLoginFill = true;
  var account = $accountJson;
  var password = $passwordJson;
  function shown(el) {
    if (!el || el.disabled || el.readOnly) return false;
    var s = window.getComputedStyle(el);
    var r = el.getBoundingClientRect();
    return s.display !== 'none' && s.visibility !== 'hidden' && r.width > 0 && r.height > 0;
  }
  function fill(el, value) {
    if (!el || !value || el.dataset.czconnectFilled === '1') return false;
    try {
      var proto = el.tagName === 'TEXTAREA' ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
      Object.getOwnPropertyDescriptor(proto, 'value').set.call(el, value);
      el.dispatchEvent(new Event('input', {bubbles: true}));
      el.dispatchEvent(new Event('change', {bubbles: true}));
      el.dataset.czconnectFilled = '1';
      return true;
    } catch (_) { return false; }
  }
  function attempt() {
    var u = document.querySelector('input#username[name="username"]');
    var p = document.querySelector('input#password[name="password"]');
    var up = document.querySelector('#username1');
    var pp = document.querySelector('#password1');
    if (u && p && up && pp) {
      if (account && u.dataset.czconnectFilled !== '1') {
        u.click();
        up.focus();
        fill(u, account);
        u.dispatchEvent(new KeyboardEvent('keydown', {bubbles: true, key: 'Process'}));
        u.dispatchEvent(new KeyboardEvent('keyup', {bubbles: true, key: 'Process'}));
        u.dispatchEvent(new Event('blur'));
        u.style.display = 'block';
        up.style.display = 'none';
      }
      if (password && p.dataset.czconnectFilled !== '1') {
        p.click();
        pp.focus();
        fill(p, password);
        p.dispatchEvent(new KeyboardEvent('keydown', {bubbles: true, key: 'Process'}));
        p.dispatchEvent(new KeyboardEvent('keyup', {bubbles: true, key: 'Process'}));
        try { if (typeof checkpwd === 'function') checkpwd(p); } catch (_) {}
        p.dispatchEvent(new Event('blur'));
        p.style.display = 'block';
        pp.style.display = 'none';
      }
      return (!account || u.dataset.czconnectFilled === '1') &&
          (!password || p.dataset.czconnectFilled === '1');
    }
    var pass = Array.prototype.slice.call(document.querySelectorAll('input[type=password]')).filter(shown)[0];
    if (!pass) return false;
    var users = Array.prototype.slice.call(document.querySelectorAll('input')).filter(function(el){
      if (!shown(el)) return false;
      var t = (el.type || 'text').toLowerCase();
      if (['text', 'tel', 'email', 'number'].indexOf(t) < 0) return false;
      var words = [el.name, el.id, el.placeholder, el.getAttribute('autocomplete'), el.getAttribute('aria-label')].join(' ').toLowerCase();
      return /user|account|login|学号|工号|账号|用户名|手机|学生/.test(words);
    });
    var user = users[0] || null;
    var ok = fill(user, account) || fill(pass, password);
    return ok;
  }
  attempt();
  var rounds = 0;
  var timer = setInterval(function(){
    rounds++;
    if (attempt() || rounds > 90) clearInterval(timer);
  }, 300);
})();
""".trimIndent()
        web.evaluateJavascript(script, null)
    }

    private fun emitStatus(kind: String, payload: Map<String, Any?>) {
        val event = JSONObject().put("kind", kind).put("payload", JSONObject(payload))
        channel.invokeMethod("event", event.toString())
    }

    private fun runAdapter(source: String) {
        web.evaluateJavascript(BRIDGE_JS, null)
        val adapter = """
            (function(){
              try {
                $source
              } catch (e) {
                window.Bridge.emit(JSON.stringify({kind:'adapterError',payload:{message:String(e && e.message || e)}}));
              }
            })();
        """.trimIndent()
        web.evaluateJavascript(adapter, null)
    }

    private fun deliver(id: String, valueJson: String) {
        val script = "window.__czResolve(${JSONObject.quote(id)}, ${JSONObject.quote(valueJson)});"
        web.evaluateJavascript(script, null)
    }

    override fun getView(): View = web

    override fun dispose() {
        channel.setMethodCallHandler(null)
        web.stopLoading()
        web.removeJavascriptInterface("Bridge")
        web.loadUrl("about:blank")
        web.destroy()
    }

    companion object {
        // Same method names and return conventions as Shiguang's injected
        // shiguangBridgePromise. Warehouse adapters can therefore run unchanged.
        private const val BRIDGE_JS = """
(function(){
  if (window.shiguangBridgePromise) return;
  var callbacks = {}, counter = 0;
  function post(kind, payload, id) {
    window.Bridge.emit(JSON.stringify({kind:kind, payload:payload||{}, id:id||null}));
  }
  function request(method, payload) {
    return new Promise(function(resolve, reject) {
      var id = 'cz_' + (++counter) + '_' + Date.now();
      callbacks[id] = {resolve:resolve, reject:reject};
      post(method, payload, id);
    });
  }
  window.__czResolve = function(id, valueJson) {
    var pending = callbacks[id];
    if (!pending) return;
    delete callbacks[id];
    try { pending.resolve(JSON.parse(valueJson)); }
    catch (e) { pending.reject(e); }
  };
  window.shiguangBridgePromise = {
    showAlert: function(titleText, tipText, defaultText) {
      return request('showAlert', {titleText:titleText||'', tipText:tipText||'', defaultText:defaultText||''});
    },
    showSingleSelection: function(titleText, items, defaultSelectedIndex) {
      return request('showSingleSelection', {
        titleText:titleText||'',
        itemsJsonString:(typeof items === 'string') ? items : JSON.stringify(items||[]),
        defaultSelectedIndex:(defaultSelectedIndex === undefined ? -1 : defaultSelectedIndex)
      });
    },
    showPrompt: function(titleText, tipText, defaultText, validatorJsFunction) {
      return request('showPrompt', {
        titleText:titleText||'', tipText:tipText||'', defaultText:defaultText||'',
        validatorJsFunction:validatorJsFunction||''
      });
    },
    saveImportedCourses: function(coursesJsonString) {
      return request('saveImportedCourses', {coursesJsonString:coursesJsonString});
    },
    saveCourseConfig: function(configJsonString) {
      return request('saveCourseConfig', {configJsonString:configJsonString});
    },
    savePresetTimeSlots: function(timeSlotsJsonString) {
      return request('savePresetTimeSlots', {timeSlotsJsonString:timeSlotsJsonString});
    },
    saveComboSchedule: function(comboScheduleJsonString) {
      return request('saveComboSchedule', {
        comboScheduleJsonString:(typeof comboScheduleJsonString === 'string') ? comboScheduleJsonString : JSON.stringify(comboScheduleJsonString||{})
      });
    }
  };
  window.shiguangBridge = {
    showToast: function(message) { post('toast', {message:String(message)}); },
    notifyTaskCompletion: function() { post('complete', {}); }
  };
})();
"""
    }
}
