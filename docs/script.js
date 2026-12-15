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
