Set-Location "C:\src\smart_crop_advisor\backend"
$pythonExe = if (Test-Path ".\disease_venv\Scripts\python.exe") { ".\disease_venv\Scripts\python.exe" } else { ".\venv\Scripts\python.exe" }
& $pythonExe -m uvicorn main:app --host 0.0.0.0 --port 8002 --log-level debug 2>&1 | Tee-Object -FilePath ".\server_log.txt"
