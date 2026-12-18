using System;
using System.Diagnostics;
using System.IO;
using System.Windows.Forms;

internal static class LauncherStub
{
    [STAThread]
    private static int Main()
    {
        string baseDirectory = AppDomain.CurrentDomain.BaseDirectory;
        string scriptPath = Path.Combine(baseDirectory, "launcher", "GasmoxianLauncher.ps1");
        if (!File.Exists(scriptPath))
        {
            MessageBox.Show("No se encontró launcher\\GasmoxianLauncher.ps1 junto al ejecutable.",
                "CTR Gasmoxian Launcher", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 2;
        }

        string powershellPath = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.System),
            "WindowsPowerShell", "v1.0", "powershell.exe");
        if (!File.Exists(powershellPath))
            powershellPath = "powershell.exe";

        try
        {
            ProcessStartInfo startInfo = new ProcessStartInfo
            {
                FileName = powershellPath,
                Arguments = "-NoLogo -NoProfile -STA -ExecutionPolicy Bypass -File \"" + scriptPath + "\"",
                WorkingDirectory = baseDirectory,
                UseShellExecute = false,
                CreateNoWindow = true,
                WindowStyle = ProcessWindowStyle.Hidden
            };

            using (Process process = Process.Start(startInfo))
            {
                if (process == null)
                    throw new InvalidOperationException("No se pudo iniciar Windows PowerShell.");
                process.WaitForExit();
                if (process.ExitCode != 0)
                {
                    MessageBox.Show("El launcher de PowerShell terminó con el código " + process.ExitCode + ".\r\n" +
                        "Revisá que Windows PowerShell 5.1 esté disponible.",
                        "CTR Gasmoxian Launcher", MessageBoxButtons.OK, MessageBoxIcon.Error);
                    return process.ExitCode;
                }
            }
            return 0;
        }
        catch (Exception ex)
        {
            MessageBox.Show("No se pudo abrir el launcher:\r\n" + ex.Message,
                "CTR Gasmoxian Launcher", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }
}
