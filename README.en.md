# SafePC-CheckUP

<p align="center"><img src="https://raw.githubusercontent.com/leonardosilvam76/SafePC-CheckUP/diagramas/cover-en.jpg" alt="SafePC-CheckUP cover in the style of a 1990s computer magazine" width="360"></p>

[Español](README.md) | **English**

**SafePC-CheckUP is a Windows tool that checks your PC, explains what to improve, and changes nothing without your permission. It works on its own or with Claude Code.**

![How SafePC-CheckUP works](https://raw.githubusercontent.com/leonardosilvam76/SafePC-CheckUP/diagramas/diagram-en.png)

> **Version 1.10** (December 2026). [See changes](CHANGELOG.md) (in Spanish). Always start with `-SoloRevisar` (check only) and back up your important files.

> **Language:** the tool's on-screen messages are in Spanish for now. To approve a change, type `SI`. See the [short glossary](#on-screen-spanish).

## What is it?

It is a PowerShell script: a program you use from a text window, with nothing to install. It is not a skill or an agent, and it has no AI inside. This repository holds the code, the instructions, and the version history.

Think of a car repair shop:

- **Repository:** the shop where everything is kept.
- **SafePC-CheckUP:** the scanner that checks the car.
- **Claude Code (optional):** the mechanic who reads the results and explains them to you.
- **You:** the owner, who approves each repair.

## How it works

1. **It checks.** This part only reads information.
2. **It explains each change:** what it does, the risk, and how to undo it.
3. **It asks.** It only continues if you type `SI`. Enter, or any other answer, means no.
4. **It saves two reports** in the `informes` folder on your computer: one before and one after. It opens that folder when it finishes.

There is no "accept all" option and no way to run it without the questions.

## Requirements

- Windows 10 (version 1607 or later) or Windows 11, with Windows PowerShell 5.1, which is already included.
- Administrator rights for some changes only. The tool asks you about this.

### Compatibility

| Windows | Does it work? |
|---|---|
| Windows 11 (Home, Pro, Enterprise, LTSC), up to 26H2 | Yes. Tested on Enterprise LTSC 2024 |
| Windows 10, version 1607 or later | Yes. Tested on Windows 10 Pro 22H2 |
| Windows on ARM processors | It should. Not tested yet; it does not recognize every audio chip |
| Windows released after 11 26H2 | To be confirmed. Microsoft will remove Windows PowerShell 5.1 in a future version, and the tool will then need to be adapted |
| Windows in S mode | No. It blocks PowerShell |
| Managed computers that restrict PowerShell | No. Ask your administrator |
| Windows Server | No. It has no restore points |
| Windows 7, 8 and 8.1 | No. They lack features the tool uses, and Microsoft no longer supports them |

If the computer is not compatible, the tool says so and changes nothing. In S mode, Windows itself shows the message.

## Get the tool

Choose one option.

**With Git** (creates a folder named `SafePC-CheckUP`):

```powershell
cd "$env:USERPROFILE\Documents"
git clone https://github.com/leonardosilvam76/SafePC-CheckUP.git
cd .\SafePC-CheckUP
```

**Without Git:** choose **Code > Download ZIP**, extract it, and rename the folder `SafePC-CheckUP-main` to `SafePC-CheckUP`. Windows may place one folder inside another: open the one that contains `Iniciar.bat`.

## Use it

1. To check without changing anything, open PowerShell in the folder and run:

   ```powershell
   .\Iniciar.bat -SoloRevisar
   ```

2. To check and decide on each change, double-click `Iniciar.bat`.

Searching for large files can take several minutes. Add `-SinArchivosGrandes` to skip it.

`Iniciar.bat` uses `-ExecutionPolicy Bypass`, which allows the script to run in that window only and does not change your Windows settings. You can read all the code in `SafePC-CheckUP.ps1` before using it.

## Before and after reports

| Report | When it is created | What it shows |
|---|---|---|
| `...-1-inicial.txt` | Before the first change | Free space, memory, programs, latest startup time, problems, and solutions |
| `...-2-final.txt` | After the changes | Before and after table with percentages, changes, remaining problems with solutions, and a copy of the first report |

Comparing startup speed requires a restart:

1. Choose **Restart** (not "Shut down").
2. Wait 5 minutes after signing in.
3. Open `Informe-Final.bat` and approve administrator access.

The final report then shows the first startup time, the new one, and the difference. Startup time varies from one restart to the next, so treat it as a guide. With `-SoloRevisar`, only the first report is created because there are no changes to compare.

### Solutions for problems

For each problem, the report says what to try first and what to do **if it cannot be repaired**: for example, replace a damaged drive, use a USB adapter if the network card fails, or reinstall Windows. It looks for warning signs in drives, the battery, devices, serious hardware errors, unexpected shutdowns, programs that crash, and internal Windows files.

These are warning signs, not a final diagnosis. It does not detect every fault, so ask a technician before you buy a part.

### Restore point before repairing Windows

Before repairing Windows, the tool always recommends a restore point. The repair replaces system files. If something fails afterward, the restore point lets you go back.

It shows whether there is one from the last 24 hours and always offers to create a new one, because going back to an older point also undoes drivers and programs installed later. It opens the **System Protection** screen, shows the steps, waits, and checks that the point was created. Only then does it ask about the repair. If no new restore point is created, the tool warns you before each repair and notes it in the report, but the decision is yours.

A restore point **does not back up your documents**. To go back, search for **System Restore** in the Start menu.

### Memory and working with AI

The tool separates two ways of using AI:

- **Cloud:** ChatGPT, Gemini, Claude, DeepSeek, Copilot, Grok, and Perplexity. The model runs on the internet, so what matters is RAM, the browser, the connection, and a supported version of Windows. You do not need a graphics card.
- **Local:** Ollama or LM Studio. The model runs on your computer, so what matters is graphics card memory (VRAM), RAM, and disk space.

| Installed RAM | Cloud AI | Local AI without a dedicated graphics card |
|---|---|---|
| Under 8 GB | May be slow or unstable | Not recommended |
| 8 to 15 GB | Basic, with few programs open | Not recommended |
| 16 to 31 GB | Comfortable | 3B to 8B models, slow |
| 32 GB or more | Comfortable | 7B to 14B models, slow |

| Graphics card memory | Local AI |
|---|---|
| 4 to 7 GB, with 16 GB of RAM | 3B to 4B models |
| 8 to 11 GB | 7B to 8B models |
| 12 to 15 GB | Models up to about 14B |
| 16 to 23 GB | Models up to about 20B |
| 24 GB or more | Models of about 30B |

"B" means billions of parameters: it shows the size of the model. These are estimates for models compressed to 4 bits.

Published requirements, checked in December 2026: [Claude Code](https://code.claude.com/docs/en/setup), Windows 10 version 1809 and 4 GB of RAM; [Ollama](https://docs.ollama.com/windows), Windows 10 22H2 and, with NVIDIA, driver 551.61 or later; [LM Studio](https://lmstudio.ai/docs/app/system-requirements), a processor with AVX2, with 16 GB of RAM and 4 GB of VRAM recommended. They may change.

This is a general guide. Optimizing the computer frees memory but does not add more. With less than 16 GB, the report shows the modules, slots, type, speed, and the maximum the computer reports. It then suggests adding one module or replacing them with a matching pair.

Before you buy, confirm the total maximum, the maximum per slot, type, voltage, and speed. Check the **official manual for your model** first, then compare with a memory finder such as [Memory-Up](https://memory-up.com/) (a US store, not affiliated with this project) or [Crucial](https://www.crucial.com/). The maximum reported by Windows is sometimes wrong.

## Use it with Claude Code

Open the folder with Claude Code and type:

```text
Check this computer and explain what I should improve.
```

Claude Code reads `CLAUDE.md`, runs the check only, and explains the report. You approve the changes yourself, in your own window, with `Iniciar.bat`.

## What it checks

- Model, Windows version, processor, and memory.
- Free space, drive health, wear, temperature, and errors (if the drive reports them), the folders that take up the most space, and files over 500 MB.
- Programs using the most memory, programs that open with Windows, and which of those are optional.
- Network: cable or Wi-Fi, signal, router and internet response, current usage, and connected programs.
- Recent startup times (requires administrator).
- Installed programs that take up the most space, and those that may be unnecessary, unwanted, or outdated.
- Installed browsers, their profiles, and the extensions in each profile: Chrome, Edge, Brave, Vivaldi, Opera, Chromium, Yandex, Epic, and Firefox.
- Which extensions call for caution, which ones to review, and which show no warnings, with the reason for each.
- Scheduled tasks and services that are not part of Windows.
- Installed remote control programs and the Windows license.
- Hosts file, proxy, DNS, remote desktop, and number of administrators.
- Registered antivirus and threats in the Microsoft Defender history.
- Processor, graphics card and its memory, and BIOS version.
- Devices with errors, and audio chips using Microsoft's generic driver.
- Signs of a backup, pending or failed updates, firewall, account control, and encryption.
- Times Windows did not shut down properly, and the likely cause.
- How ready the computer is for cloud and local AI.
- Windows support status and, if it has ended, Windows 11 requirements and upgrade options for the computer.

## Changes it can offer

| Change | Administrator | Can it be undone? |
|---|---|---|
| Create a restore point | Yes | Yes |
| Delete temporary files older than 7 days | No | No |
| Close programs using a lot of memory, one at a time | No | Yes, by opening them again |
| Stop an optional program from opening with Windows, one at a time | Only for some | Yes, from Task Manager |
| Empty the Recycle Bin | No | No |
| Delete files stuck in the Recycle Bin, if any | No | No |
| Look for errors on the Windows drive, without repairing them | Yes | Changes nothing |
| Open the Windows RAM test, if there are signs of a fault | No | Changes nothing; the test restarts the computer |
| Turn off hibernation and Fast Startup | Yes | Yes, with `powercfg /hibernate on` |
| Look for malware with a Microsoft Defender quick scan, if Defender is active | Yes | Quarantined items can be restored |
| Open Windows Security to scan with another antivirus, if Defender is not active | No | Changes nothing by itself |
| Clean up old Windows components | Yes | No |
| Repair the Windows image with DISM, if it is damaged (downloads files from Windows Update) | Yes | With a restore point |
| Repair Windows files with `sfc` | Yes | With a restore point |
| Look for compatible memory online, if there is less than 16 GB and it can be upgraded | No | Changes nothing; sends the model to the search engine |
| See the devices connected to your network | No | Changes nothing; the list is only shown on screen |
| Open the router page or measure internet speed | No | Changes nothing by itself |
| Open the backup, apps, startup, sound, power, and data usage pages | No | Changes nothing by itself |

### Speed and network

At the end of the check, **Plan para dejarlo más rápido** (plan to make it faster) lists what helps most, in order: space, cleanup, startup programs, and memory.

The **Red e internet** (network and internet) section helps you tell whether the slowness comes from your computer, the Wi-Fi, or your provider. Keep in mind:

- A PC can only measure **its own** usage. To see how much each device uses, or to limit it, you need to open the router.
- The device search needs your approval and is not offered on networks marked as public. Use it only on your own network or with permission from whoever manages it.
- The tool does not enter other devices, does not disconnect them, and does not ask for the Wi-Fi or router password.

### If Windows is no longer supported

The report explains why you should upgrade and compares the computer with the Windows 11 requirements: current, minimum, and recommended values. It then lists the options for that hardware: upgrading, what to turn on in the BIOS, which part to replace, or whether to replace the computer. If there are hardware problems, it recommends fixing them first.

Processor compatibility is a guide only. Confirm it with Microsoft's **PC Health Check** app. The tool does not install Windows or change the BIOS.

## Physical check

No program can confirm some faults. The report ends with a checklist, ordered by the signs found on the computer, that says what you can check and what needs a technician:

- Power supply, outlet, and cables; or charger and battery on a laptop.
- Dust, fans, thermal paste, and processor temperature.
- Motherboard, RAM modules, and graphics card.
- Drive noises, screen, keyboard, camera, sound, and ports.

Unplug the computer before opening it. **Never open the power supply** or handle a swollen battery.

## What it does not do

- It does not download or install drivers or programs.
- It does not delete documents, downloads, or large files. It only lists them.
- It does not uninstall programs or force them to close.
- It does not turn off or configure your antivirus.
- It does not declare a program malicious because of its name. It points it out for you to review, and it does not replace an antivirus.
- It does not turn off tasks, services, or extensions: it only lists them. From browsers, it reads the profiles and each extension's name and permissions, and checks the profile settings to see whether any extension it could not read is still registered. It does not read your history, bookmarks, or passwords.
- It does not limit or disconnect other devices on the network.
- The script does not send personal data over the internet. It runs a connection test (ping) to `1.1.1.1` and, if you approve the search for compatible memory, sends the computer model to the search engine.

## On-screen Spanish

| Spanish | English |
|---|---|
| Qué hace | What it does |
| Riesgo | Risk |
| Deshacer | How to undo it |
| Escribe SI para autorizar, o presiona Enter para omitir | Type SI to approve, or press Enter to skip |
| Hecho / Omitido | Done / Skipped |
| Informe guardado en | Report saved to |

## Privacy

The report replaces the path to your personal folder with `%USERPROFILE%`, but it may include the names of files, programs, tasks, and extensions. Review it before sharing. The list of devices on your network and the names of administrators and browser profiles are only shown on screen: the report stores just the number. Git ignores the `informes` folder so it is not published by accident.

If you use Claude Code, Claude reads the report to explain it, so its contents are processed by Anthropic's services. To keep everything on your computer, use `Iniciar.bat` only.

## Report a problem

Open an issue with your Windows version, computer model, and the error message. Do not attach the full report without reviewing it.

## Support this project

SafePC-CheckUP is free and complete for everyone. If it helped you, you can support its development with a voluntary donation on [GitHub Sponsors](https://github.com/sponsors/leonardosilvam76). Donating does not unlock features or include support.

## License and ownership

Copyright (c) 2026 Leonardo César Silva Muñoz ([leonardosilvam76](https://github.com/leonardosilvam76)).

Released under the [MIT License](LICENSE): you may use, modify, and share it as long as you keep the copyright and license notice. It comes with no warranty.
