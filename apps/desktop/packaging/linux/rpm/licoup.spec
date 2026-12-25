Name: lico
Version: ${LICOUP_VERSION}
Release: 1%{?dist}
Summary: Official Lico client
License: AGPL-3.0-or-later
URL: https://github.com/LicoLand/Lico
BuildArch: ${LICOUP_RPM_ARCH}
Requires: gtk3, glibc, libstdc++

%description
Lico manages local AI agent conversations and secure peer connectivity.

%install
mkdir -p %{buildroot}%{_libexecdir}/lico %{buildroot}%{_bindir}
cp -a %{_sourcedir}/bundle/. %{buildroot}%{_libexecdir}/lico/
ln -s ../libexec/lico/lico %{buildroot}%{_bindir}/lico

%files
%{_libexecdir}/lico
%{_bindir}/lico
