import 'dart:convert';

String buildRecaptchaHtml(String siteKey) {
  final encodedSiteKey = jsonEncode(siteKey);
  return '''
<!doctype html>
<html>
<head>
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <style>
    html, body { margin: 0; padding: 0; overflow: hidden; background: #fff; }
    #recaptcha { width: 304px; height: 78px; }
  </style>
  <script>
    let tutorMatchCaptchaId = null;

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

    function renderTutorMatchCaptcha() {
      tutorMatchCaptchaId = grecaptcha.render('recaptcha', {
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
          sendTutorMatchCaptcha(
            'error',
            'Google reCAPTCHA could not load. Check your connection and try again.'
          );
        }
      });
    }

    function resetTutorMatchCaptcha() {
      if (window.grecaptcha && tutorMatchCaptchaId !== null) {
        grecaptcha.reset(tutorMatchCaptchaId);
      }
    }

    window.addEventListener('message', function(event) {
      if (event.data && event.data.source === 'tutormatch-captcha-parent' &&
          event.data.type === 'reset') {
        resetTutorMatchCaptcha();
      }
    });
  </script>
  <script src="https://www.google.com/recaptcha/api.js?onload=renderTutorMatchCaptcha&render=explicit"
          async defer></script>
</head>
<body>
  <div id="recaptcha"></div>
</body>
</html>
''';
}
