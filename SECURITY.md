# Security and privacy

DiveCue runs in the signed-in Windows desktop session. Use it only with trusted local clients. The desktop agent interacts with the foreground, so close sensitive windows before starting a task.

- Keep the relay on loopback. Never expose its port, session key or control data to a public network.
- Treat prompts, tool responses, session files, history, recordings and logs as private. Do not attach them to public issues.
- Configure saved queries for read-only operations with the least access needed. Confirm MCP task submission in the calling client.
- Use an isolated mock and synthetic inputs when reporting a problem. For security issues use a private maintainer channel or GitHub private vulnerability reporting if enabled.

Pull requests should use offline tests. Never add a real desktop session, live task, account, credential or UAC prompt to CI.
