{
  lib,
  python3Packages,
  fetchurl,
}:
python3Packages.buildPythonApplication rec {
  pname = "linux-arctis-manager";
  version = "2.5.0-b4";
  format = "wheel";

  src = fetchurl {
    url = "https://github.com/elegos/Linux-Arctis-Manager/releases/download/v2.5.0-beta4/linux_arctis_manager-2.5.0b4-py3-none-any.whl";
    sha256 = "c2d9fc9587976db641f96d84f0835209ca675bc769a3ff2c087aef112a7fa6e8";
  };

  nativeBuildInputs = [
    python3Packages.wheel
  ];

  propagatedBuildInputs = with python3Packages; [
    dbus-next
    pulsectl
    pyside6
    pyudev
    pyusb
    ruamel-yaml
    huggingface-hub
    requests
    vdf
  ];

  pythonRelaxDeps = ["pyside6"];

  meta = with lib; {
    description = "Open-source replacement for SteelSeries GG to manage Arctis headsets on Linux.  Use lam-gui --no-enforce-systemd.";
    homepage = "https://github.com/elegos/Linux-Arctis-Manager";
    license = licenses.gpl3Only;
    maintainers = with maintainers; [];
    platforms = platforms.linux;
  };
}
