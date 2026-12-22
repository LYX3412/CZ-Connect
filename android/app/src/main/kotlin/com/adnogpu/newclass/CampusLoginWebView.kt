package com.adnogpu.newclass

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Bitmap
import android.view.View
import android.view.ViewGroup
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import org.json.JSONObject

/** Native in-app sign-in browser. Credentials are only filled into the page. */
class CampusLoginWebViewFactory : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        CampusLoginWebView(context, args as? Map<*, *> ?: emptyMap<Any?, Any?>())
}

private class CampusLoginWebView(
    context: Context,
    params: Map<*, *>,
) : PlatformView {
    private val web = WebView(context)
    private val account = params["account"] as? String ?: ""
    private val password = params["password"] as? String ?: ""
    private val url = params["url"] as? String ?: "about:blank"

    init {
        web.layoutParams = ViewGroup.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.MATCH_PARENT,
        )
        web.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            setSupportZoom(true)
            builtInZoomControls = true
            displayZoomControls = false
            allowFileAccess = false
            allowContentAccess = false
            mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
            userAgentString = "$userAgentString NewClassCampusLogin/1.0"
        }
        @Suppress("DEPRECATION")
        web.webViewClient = object : WebViewClient() {
            override fun onPageStarted(view: WebView?, url: String?, favicon: Bitmap?) {
                super.onPageStarted(view, url, favicon)
            }

            override fun onPageFinished(view: WebView?, url: String?) {
                super.onPageFinished(view, url)
                if (url?.startsWith("https://") == true) injectCredentials()
            }
        }
        web.loadUrl(url)
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun injectCredentials() {
        if (account.isEmpty() && password.isEmpty()) return
        val accountJson = JSONObject.quote(account)
        val passwordJson = JSONObject.quote(password)
        val script = """
(function(){
  if (window.__newclassLoginFill) return;
  window.__newclassLoginFill = true;
  var account = $accountJson;
  var password = $passwordJson;
  function shown(el) {
    if (!el || el.disabled || el.readOnly) return false;
    var s = window.getComputedStyle(el);
    var r = el.getBoundingClientRect();
    return s.display !== 'none' && s.visibility !== 'hidden' && r.width > 0 && r.height > 0;
  }
  function fill(el, value) {
    if (!el || !value || el.dataset.newclassFilled === '1') return false;
    try {
      var proto = el.tagName === 'TEXTAREA' ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
      var setter = Object.getOwnPropertyDescriptor(proto, 'value').set;
      setter.call(el, value);
      el.dispatchEvent(new Event('input', {bubbles: true}));
      el.dispatchEvent(new Event('change', {bubbles: true}));
      el.dataset.newclassFilled = '1';
      return true;
    } catch (_) { return false; }
  }
  function score(el) {
    var text = [el.name, el.id, el.placeholder, el.getAttribute('autocomplete'), el.getAttribute('aria-label')].join(' ').toLowerCase();
    var parentText = '';
    try { parentText = (el.closest('label, .form-item, .el-form-item, .ant-form-item, .login-item, .van-field') || el.parentElement || el).innerText || ''; } catch (_) {}
    text += ' ' + parentText.toLowerCase();
    if (/user|account|login|学号|工号|账号|用户名|手机|学生/.test(text)) return 3;
    if (/captcha|验证码|randnumber|random|密码|password/.test(text)) return -2;
    return 1;
  }
  function attempt() {
    // 教务 CAS uses placeholder inputs (#username1 / #password1) with its own
    // focus handlers which reveal the real, hidden fields. Focus the placeholders
    // first so the form visibly switches to #username / #password; only then
    // fill them. Filling hidden fields without triggering those handlers leaves
    // the page looking empty even though the form values changed.
    var casUser = document.querySelector('input#username[name="username"]');
    var casPass = document.querySelector('input#password[name="password"]');
    var casUserPlaceholder = document.querySelector('#username1');
    var casPassPlaceholder = document.querySelector('#password1');
    if (casUser && casPass && casUserPlaceholder && casPassPlaceholder) {
      try {
        if (account) {
          if (casUser.dataset.newclassFilled !== '1') {
            casUser.click();
            casUserPlaceholder.focus();
            fill(casUser, account);
            casUser.dispatchEvent(new KeyboardEvent('keydown', {bubbles: true, key: 'Process'}));
            casUser.dispatchEvent(new KeyboardEvent('keyup', {bubbles: true, key: 'Process'}));
            casUser.dispatchEvent(new Event('blur'));
          }
        }
        if (password) {
          if (casPass.dataset.newclassFilled !== '1') {
            casPass.click();
            casPassPlaceholder.focus();
            fill(casPass, password);
          }
          // The CAS page recalculates password strength on keyup/blur.
          casPass.focus();
          casPass.dispatchEvent(new KeyboardEvent('keydown', {bubbles: true, key: 'Process'}));
          casPass.dispatchEvent(new KeyboardEvent('keypress', {bubbles: true, key: 'a', charCode: 97}));
          casPass.dispatchEvent(new KeyboardEvent('keyup', {bubbles: true, key: 'a', keyCode: 65, which: 65}));
          try { if (typeof checkpwd === 'function') checkpwd(casPass); } catch (_) {}
          casPass.dispatchEvent(new Event('blur'));
        }
        // Some revisions of the CAS skin only reveal the real inputs through
        // CSS classes. Keep the values visible so the sign-in state is clear.
        if (account) { casUser.style.display = 'block'; casUserPlaceholder.style.display = 'none'; }
        if (password) { casPass.style.display = 'block'; casPassPlaceholder.style.display = 'none'; }
      } catch (_) {}
      return casUser.dataset.newclassFilled === '1' &&
          casPass.dataset.newclassFilled === '1';
    }
    var pass = Array.prototype.slice.call(document.querySelectorAll('input[type=password]')).filter(shown)[0];
    if (!pass) return false;
    var candidates = Array.prototype.slice.call(document.querySelectorAll('input')).filter(function(el){
      if (!shown(el)) return false;
      var t = (el.type || 'text').toLowerCase();
      return ['text', 'tel', 'email', 'number'].indexOf(t) >= 0;
    });
    candidates.sort(function(a,b){ return score(b) - score(a); });
    var user = candidates.length > 0 && score(candidates[0]) > 0 ? candidates[0] : null;
    var filledUser = fill(user, account);
    var filledPass = fill(pass, password);
    return filledUser || filledPass || (user && user.dataset.newclassFilled === '1') || pass.dataset.newclassFilled === '1';
  }
  attempt();
  var rounds = 0;
  var timer = setInterval(function(){
    rounds++;
    if (attempt() || rounds > 90) clearInterval(timer);
  }, 300);
  // The academic system uses Kingosoft's local login at /cas/login.action.
  // Once the visible fields have been filled from the local account vault,
  // submit its normal login handler. Campus-service sign-in keeps its
  // official interactive flow (including any verification it requests).
  if (location.hostname === 'jwxt.chzc.edu.cn' &&
      location.pathname.indexOf('/cas/login.action') === 0) {
    var autoTries = 0;
    var autoLogin = setInterval(function(){
      autoTries++;
      var u = document.querySelector('input#username[name="username"]');
      var p = document.querySelector('input#password[name="password"]');
      var ready = u && p && u.dataset.newclassFilled === '1' &&
          p.dataset.newclassFilled === '1';
      if (ready && typeof checkrand === 'function') {
        clearInterval(autoLogin);
        if (!sessionStorage.getItem('newclassAcademicSubmitted')) {
          sessionStorage.setItem('newclassAcademicSubmitted', '1');
          checkrand();
        }
      } else if (autoTries > 80) {
        clearInterval(autoLogin);
      }
    }, 250);
  }
})();
""".trimIndent()
        web.evaluateJavascript(script, null)
    }

    override fun getView(): View = web

    override fun dispose() {
        web.stopLoading()
        web.loadUrl("about:blank")
        web.destroy()
    }
}
