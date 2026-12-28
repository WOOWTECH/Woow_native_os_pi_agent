# Third-party notices: Pi Agent Tray (windows/tray)

`Program.cs`, `Support.cs` and `app.manifest` in this folder are forked from the Windows launcher of upstream Pi Web,
`packaging/windows/launcher/` at tag `v0.25.0` (commit `167d493`) of https://github.com/agegr/pi-web, and changed for
the kit (see the header of each file). `Strings.cs` adapts the words of upstream's `packaging/locales/en.lproj` and
`zh-Hant.lproj` tables. `Wsl.cs`, `SelfTest.cs` and `pi-agent.ico` (drawn from the kit's own
`rootfs/share/pi-agent/pi-agent.svg`) are the kit's own.

Upstream Pi Web is distributed under the MIT License:

```
MIT License

Copyright (c) 2026 agegr

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
