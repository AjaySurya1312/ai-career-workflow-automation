# AI-Powered Personal Career & Workflow Automation System

A **human-in-the-loop AI workflow system** combining an autonomous coding/browser agent, PowerShell event-driven background listeners (`ntfy.sh`), and an Obsidian/Markdown knowledge base to coordinate daily skill logging, career profile maintenance, role-tailored single-page PDF resume preparation, and job-application staging.

---

## Architecture Overview

```mermaid
flowchart LR
    Phone["Mobile Device (ntfy app)"] -->|CMD_TOPIC| Listener["listen-phone.ps1\n(Mutex + 5s Debounce)"]
    Listener -->|Stage 0: Seen & Queued| Alert["notify-phone.ps1\n(ALERT_TOPIC)"]
    Listener -->|Appends sanitized task| Inbox["phone-commands.md"]
    Listener -->|Static prompt wake-up| Agent["Autonomous AI Agent\n(Antigravity + SKILL.md)"]
    Agent <--> KB["Obsidian / Markdown KB\n(master-profile, job-criteria, applications)"]
    Agent -->|Ping 1 / 2 / 3| Alert
    Alert -->|Push notifications| Phone
    Agent -->|Stage only — never auto-submit| Review["Human Review Gate"]
```

---

## Key Engineering Highlights

### 1. Event-Driven Two-Way Mobile Command Bridge (`listen-phone.ps1` & `notify-phone.ps1`)
- **Single-Instance Mutex Locking:** Uses a named OS mutex (`System.Threading.Mutex`) so duplicate background listeners cannot spawn overlapping runs.
- **5-Second Debounce Window:** Batches rapid consecutive phone messages before triggering a single agent wake-up (`agentapi.bat`).
- **3-Stage Push Notification Receipts:**
  - **Stage 0 (`Seen & Queued`):** Sent immediately upon message arrival via `ntfy.sh`.
  - **Ping 1 (`Started Working`):** Sent as soon as the agent opens `phone-commands.md` and records `Started: <IST>`.
  - **Ping 2 (`Step Updates`):** Brief progress pings for multi-step workflows.
  - **Ping 3 (`Done — Summary` / `Blocked — Needs Input`):** Final status summary with `Seen`, `Started`, and `Finished` IST timestamps.

### 2. Security & Human-in-the-Loop Guardrails
- **Zero Message Interpolation in Prompts:** `listen-phone.ps1` passes only a fixed static prompt to the agent — incoming command text is never interpolated into shell arguments.
- **Untrusted Command Isolation:** Entries in `phone-commands.md` are treated strictly as high-level intent; raw shell commands, arbitrary script execution, file deletions, and download URLs are blocked.
- **Strict PII & Document Boundaries:** Hard exclusion on government IDs and financial/bank documents; sensitive fields (emails, phone numbers, topic IDs, private message bodies) are excluded from push alerts.
- **Mandatory Human Approval Gates:** Job application forms are pre-filled and staged for review, stopping before final submission (`Submit application`).

### 3. Obsidian / Markdown Knowledge Base (`templates/`)
- **`master-profile.md`:** Single source of truth for verified experience, projects, skills, education, and certifications.
- **`daily-logs.md`:** Chronological daily engineering and learning log.
- **`job-criteria.md`:** Role filters, location preferences, stipend thresholds, and shift-review flags.
- **`applications.md`:** Audit log of tailored resumes, companies, and application statuses.

---

## Repository Structure

```text
.
├── listen-phone.ps1                # Long-running ntfy.sh SSE listener with mutex & debounce
├── notify-phone.ps1                # Push-notification helper for 3-stage receipts
├── notify-config.example.txt       # Topic configuration template (copy to notify-config.txt)
├── templates/
│   ├── master-profile.example.md   # Career knowledge base schema
│   ├── daily-logs.example.md       # Daily check-in log template
│   ├── job-criteria.example.md     # Role & compensation filter rules
│   └── applications.example.md     # Application tracking ledger
└── .gitignore                      # Excludes secrets, logs, personal KB files, and PDFs
```

---

## Setup

1. **Configure private `ntfy.sh` topics:**
   ```powershell
   Copy-Item notify-config.example.txt notify-config.txt
   # Edit notify-config.txt with separate ALERT_TOPIC and CMD_TOPIC values
   ```
2. **Initialize your local Markdown / Obsidian knowledge base** from the files in `templates/`.
3. **Test a push notification:**
   ```powershell
   .\notify-phone.ps1 -Title "Setup Test" -Message "Alert pipeline ready." -Tags "white_check_mark"
   ```
4. **Run the command listener (single poll or continuous daemon):**
   ```powershell
   # Single poll check
   .\listen-phone.ps1 -Once

   # Continuous background listener
   .\listen-phone.ps1
   ```

---

## Tech Stack
- **Automation & Scripting:** PowerShell, Windows Mutex & HTTP Streaming (`System.Net.Http`)
- **AI & Orchestration:** Prompt Engineering, Skill-Driven Agent Workflows (`SKILL.md`), Human-in-the-Loop Controls
- **Messaging & Knowledge Base:** `ntfy.sh`, Obsidian, Markdown, Git/GitHub
