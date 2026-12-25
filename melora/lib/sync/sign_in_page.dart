/// The page the browser shows once Google has sent the user back.
String signInPage({required bool allowed}) {
  final title = allowed ? 'You’re signed in' : 'Nothing was shared';
  final text = allowed
      ? 'Melora is syncing your library. You can close this tab and go back to the app.'
      : 'Melora didn’t get access, and nothing left your computer. You can close this tab.';
  return '''
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>$title</title>
<style>
:root{color-scheme:dark}
*{box-sizing:border-box}
body{margin:0;min-height:100vh;display:grid;place-items:center;padding:32px;background:#111017;color:#f7f3ff;
font:16px/1.55 "Segoe UI",system-ui,sans-serif}
main{max-width:420px;text-align:center}
.disc{width:148px;height:148px;margin:0 auto 32px;border-radius:50%;display:grid;place-items:center;
background:repeating-radial-gradient(circle,#0d0b12 0 3px,#1f1a2a 3px 4px);
box-shadow:0 24px 60px -20px #000;animation:in .7s cubic-bezier(.2,.8,.2,1) both}
.disc::before{content:"";width:54px;height:54px;border-radius:50%;background:${allowed ? '#c2a9ff' : '#534c66'};
box-shadow:inset 0 0 0 22px ${allowed ? '#c2a9ff' : '#534c66'},inset 0 0 0 27px #111017}
h1{font-size:30px;line-height:1.1;letter-spacing:-.03em;margin:0 0 12px}
p{margin:0;color:#aca2bb}
@keyframes in{from{transform:translateX(-40px) rotate(-120deg);opacity:0}}
@media (prefers-reduced-motion:reduce){.disc{animation:none}}
</style>
</head>
<body><main><div class="disc"></div><h1>$title</h1><p>$text</p></main></body>
</html>
''';
}
