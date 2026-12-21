# Security and privacy

DiveCue runs in the signed-in Windows desktop session. Use it only with trusted local clients. The desktop agent interacts with the foreground, so close sensitive windows before starting a task.

- Keep the relay on loopback. Never expose its port, session key or control data to a public network.
- Desktop execution uses the local control credential. By default Skydive can open and switch between applications, with no application allowlist. Any program running as the same Windows user may be able to invoke the CLI. Even the optional Edge scope is a prompt, not an OS sandbox. Supervise each task, close private windows and stop Skydive if it departs from the requested action. A finished task or window text match cannot prove publication.
- Treat prompts, tool responses, session files, history, recordings and logs as private. Do not attach them to public issues.
- Configure saved queries for read-only operations with the least access needed. Confirm MCP task submission in the calling client.
- Use an isolated mock and synthetic inputs when reporting a problem. For security issues use a private maintainer channel or GitHub private vulnerability reporting if enabled.

Pull requests should use offline tests. Never add a real desktop session, live task, account, credential or UAC prompt to CI.
