%global debug_package %{nil}

Name: dtu-monitor
Version: %{dtu_version}
Release: %{dtu_build}
Summary: Bluetooth diagnostics for airsoft DTUs
License: Unspecified
Source0: dtu-monitor.tar.gz
Requires: bluez
Requires: gtk3

%description
Flutter desktop client for diagnostics and settings of airsoft DTUs V2.0 Bluetooth.

%prep
%setup -q -c -T -a 0

%install
mkdir -p "%{buildroot}"
cp -a . "%{buildroot}/"

%files
/opt/dtu-monitor
/usr/share/applications/dev.vadim.l.airsoft.dtu.monitor.desktop
/usr/share/icons/hicolor/256x256/apps/dtu-monitor.png
