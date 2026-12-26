# app_ui: the App UI without a board

`mock.ps1` serves `components/ui_http_server/html/app.html` and answers its requests with sample
data, to work on the page or try it out (PowerShell 7):

```
pwsh -NoProfile -File test/app_ui/mock.ps1      # then open http://localhost:8099/
```

With `-Amp` it is a board with a TAS5805M (Louder, Audio Brick): the amplifier settings are kept and
printed as the page sends them. With `-AmpBroken` the amplifier doesn't answer.

The device password works as on the board: `mock.ps1` has its own implementation of the board's side of
[web_auth](../../components/web_auth/README.md) and prints the changes it accepted. This needs Python in
the path; `-NoAuth` is a board built without it, and with `-Closed` the time to set the first password is
over. The firmware upload is imitated; other settings are accepted but not kept.

`images.ps1` makes the pictures in `doc/img` from `scene.html`, which shows the real page in its
screens (Windows with Microsoft Edge). Run it again after a change of the page.
