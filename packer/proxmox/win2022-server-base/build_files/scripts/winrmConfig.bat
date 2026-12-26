rem basic config for winrm
cmd.exe /c winrm quickconfig -q

rem allow unencrypted traffic, and configure auth to use basic username/password auth
cmd.exe /c winrm set winrm/config/service @{AllowUnencrypted="true"}
cmd.exe /c winrm set winrm/config/service/auth @{Basic="true"}

rem allow WinRM HTTP (5985) only from the homelab build network instead of enabling
rem the broad "remote administration" firewall rule group
cmd.exe /c netsh advfirewall firewall add rule name="WinRM HTTP 5985 build network" dir=in action=allow protocol=TCP localport=5985 remoteip=10.135.100.0/24 profile=any

rem restart winrm
cmd.exe /c net stop winrm
cmd.exe /c net start winrm