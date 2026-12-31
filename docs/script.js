const copyStatus = document.querySelector("#copy-status");
let copyTimer;

for (const button of document.querySelectorAll("[data-copy]")) {
  if (!navigator.clipboard?.writeText) continue;
  button.hidden = false;
  button.addEventListener("click", async () => {
    const command = document.getElementById(button.dataset.copy);
    clearTimeout(copyTimer);
    try {
      await navigator.clipboard.writeText(command.textContent);
      copyStatus.textContent = "Install command copied.";
    } catch {
      copyStatus.textContent = "Could not copy automatically. Select and copy the command.";
    }
    copyTimer = setTimeout(() => { copyStatus.textContent = ""; }, 4000);
  });
}

const unix = {
  label: "macOS and Linux",
  command: document.querySelector("#install-command").textContent,
  file: "installer.sh",
  note: document.querySelector("#manager-note").innerHTML,
  other: "Show Windows",
};
const windows = {
  label: "Windows (PowerShell)",
  command: "Invoke-WebRequest -UseBasicParsing `\n  https://install.mufi-lang.org/installer.ps1 -OutFile installer.ps1\npowershell -ExecutionPolicy Bypass -File .\\installer.ps1 install",
  file: "installer.ps1",
  note: "The PowerShell installer puts both commands in <code>%LOCALAPPDATA%\\MufiZ\\bin</code>. Rerun the installer if either launcher is missing. It reuses your saved toolchain.",
  other: "Show macOS and Linux",
};
const osSwitch = document.querySelector("#os-switch");
const managerCommands = [...document.querySelectorAll(".commands code")].map((code) => [code, code.textContent]);
let os;

function showOs(next) {
  os = next;
  document.querySelector("#os-label").textContent = os.label;
  document.querySelector("#install-command").textContent = os.command;
  const download = document.querySelector("#download");
  download.href = os.file;
  download.textContent = `Download ${os.file}`;
  document.querySelector("#manager-note").innerHTML = os.note;
  for (const [code, text] of managerCommands) {
    code.textContent = os === windows ? text.replace(/^sudo /, "") : text;
  }
  osSwitch.textContent = os.other;
}

showOs(/^win/i.test(navigator.userAgentData?.platform || navigator.platform) ? windows : unix);
osSwitch.hidden = false;
osSwitch.addEventListener("click", () => showOs(os === windows ? unix : windows));
