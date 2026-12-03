import 'dart:convert';

String buildRecaptchaHtml(String siteKey) {
  final encodedSiteKey = jsonEncode(siteKey);
  return '''
<!doctype html>
<html>
<head>
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <style>
    html, body {
      width: 304px;
      height: 100px;
      margin: 0;
      padding: 0;
      overflow: hidden;
      background: #fff;
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto,
        Arial, sans-serif;
      color: #5f6368;
    }
    #recaptcha {
      width: 304px;
      height: 78px;
      display: flex;
      justify-content: center;
    }
    #status {
      position: absolute;
      inset: 0;
      display: flex;
      flex-direction: column;
      align-items: center;
      justify-content: center;
      gap: 8px;
      padding: 14px;
      box-sizing: border-box;
      text-align: center;
      background: #fff;
    }
    #status[hidden] { display: none; }
    .spinner {
      width: 22px;
      height: 22px;
      border: 2px solid #e6e8eb;
      border-top-color: #de5d35;
      border-radius: 50%;
      animation: spin 0.9s linear infinite;
    }
    #status-title {
      font-size: 13px;
      font-weight: 600;
      color: #3c4043;
    }
    #status-detail {
      font-size: 12px;
      line-height: 1.45;
      color: #80868b;
    }
    @keyframes spin { to { transform: rotate(360deg); } }
  </style>
  <script>
    const TUTORMATCH_COLLAPSED_HEIGHT = 100;
    const TUTORMATCH_EXPANDED_HEIGHT = 600;

    let tutorMatchCaptchaId = null;
    let tutorMatchRendered = false;
    let tutorMatchExpanded = false;
    let tutorMatchLoadTimer = null;
    let tutorMatchFailed = false;

    function sendTutorMatchCaptcha(type, value) {
      const payload = JSON.stringify({
        source: 'tutormatch-recaptcha',
        type: type,
        value: value || ''
      });

      if (window.TutorMatchCaptcha &&
          typeof window.TutorMatchCaptcha.postMessage === 'function') {
        window.TutorMatchCaptcha.postMessage(payload);
      } else if (window.parent !== window) {
        window.parent.postMessage(payload, '*');
      }
    }

    function setTutorMatchStatus(title, detail) {
      const status = document.getElementById('status');
      if (!status) return;
      if (!title) {
        status.hidden = true;
        return;
      }
      status.hidden = false;
      const spinner = document.getElementById('status-spinner');
      if (spinner) spinner.hidden = true;
      const titleNode = document.getElementById('status-title');
      const detailNode = document.getElementById('status-detail');
      if (titleNode) titleNode.textContent = title;
      if (detailNode) detailNode.textContent = detail;
    }

    function applyTutorMatchSize(expanded) {
      if (expanded === tutorMatchExpanded) return;
      tutorMatchExpanded = expanded;
      const height = expanded
          ? TUTORMATCH_EXPANDED_HEIGHT
          : TUTORMATCH_COLLAPSED_HEIGHT;
      document.documentElement.style.height = height + 'px';
      document.body.style.height = height + 'px';
      sendTutorMatchCaptcha('resize', expanded ? 'expanded' : 'collapsed');
    }

    function tutorMatchChallengeIsVisible() {
      return Array.prototype.some.call(
        document.querySelectorAll('iframe'),
        function (frame) {
          const src = (frame.getAttribute('src') || '').toLowerCase();
          const title = (frame.getAttribute('title') || '').toLowerCase();
          return (src.indexOf('bframe') !== -1 ||
                  title.indexOf('challenge') !== -1) &&
              src.indexOf('/recaptcha/') !== -1;
        }
      );
    }

    function syncTutorMatchSize() {
      if (!tutorMatchRendered) return;
      applyTutorMatchSize(tutorMatchChallengeIsVisible());
    }

    function failTutorMatchCaptcha(message) {
      tutorMatchRendered = false;
      tutorMatchFailed = true;
      if (tutorMatchLoadTimer) {
        clearTimeout(tutorMatchLoadTimer);
        tutorMatchLoadTimer = null;
      }
      setTutorMatchStatus('Security check unavailable', message);
      sendTutorMatchCaptcha('error', message);
    }

    function renderTutorMatchCaptcha() {
      try {
        if (!window.grecaptcha ||
            typeof window.grecaptcha.render !== 'function') {
          throw new Error('reCAPTCHA did not finish loading.');
        }
        tutorMatchCaptchaId = window.grecaptcha.render('recaptcha', {
          sitekey: $encodedSiteKey,
          theme: 'light',
          size: 'normal',
          callback: function(token) {
            sendTutorMatchCaptcha('verified', token);
          },
          'expired-callback': function() {
            sendTutorMatchCaptcha('expired', '');
          },
          'error-callback': function() {
            failTutorMatchCaptcha(
              'Google reCAPTCHA could not verify this browser. Check your connection and try again.'
            );
          }
        });
        tutorMatchRendered = true;
        if (tutorMatchLoadTimer) {
          clearTimeout(tutorMatchLoadTimer);
          tutorMatchLoadTimer = null;
        }
        setTutorMatchStatus(null);
      } catch (error) {
        failTutorMatchCaptcha(
          'Google reCAPTCHA could not start. Check the site key and connection, then try again.'
        );
      }
    }

    function resetTutorMatchCaptcha() {
      if (window.grecaptcha && tutorMatchCaptchaId !== null) {
        grecaptcha.reset(tutorMatchCaptchaId);
        applyTutorMatchSize(false);
      }
    }

    window.addEventListener('message', function(event) {
      if (event.data && event.data.source === 'tutormatch-captcha-parent' &&
          event.data.type === 'reset') {
        resetTutorMatchCaptcha();
      }
    });

    window.addEventListener('load', function() {
      if (!tutorMatchRendered && !tutorMatchFailed) {
        tutorMatchLoadTimer = setTimeout(function() {
          if (!tutorMatchRendered) {
            failTutorMatchCaptcha(
              'Google reCAPTCHA took too long to load. Check your connection and try again.'
            );
          }
        }, 15000);
      }
      if (window.MutationObserver) {
        new MutationObserver(syncTutorMatchSize).observe(
          document.documentElement,
          { childList: true, subtree: true }
        );
      }
      setInterval(syncTutorMatchSize, 800);
    });
  </script>
  <script src="https://www.recaptcha.net/recaptcha/api.js?onload=renderTutorMatchCaptcha&render=explicit"
          async defer
          onerror="failTutorMatchCaptcha('Google reCAPTCHA failed to load. Check your connection and site settings.')"></script>
</head>
<body>
  <div id="status">
    <div id="status-spinner" class="spinner"></div>
    <div id="status-title">Loading security check…</div>
    <div id="status-detail">This only takes a moment.</div>
  </div>
  <div id="recaptcha"></div>
</body>
</html>
''';
}
