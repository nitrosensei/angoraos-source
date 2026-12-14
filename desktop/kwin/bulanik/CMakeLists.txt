cmake_minimum_required(VERSION 3.16)
project(angora-bulanik CXX)
# KWin gerçek bulanıklık ipucu (org_kde_kwin_blur, KWindowEffects) için küçük QML eklentisi:
#   import org.angoraos.bulanik
#   Bulanik { pencere: w; bolgeler: [Qt.rect(...)]; yaricap: 12 }
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
find_package(Qt6 REQUIRED COMPONENTS Core Gui Qml)
find_package(KF6WindowSystem REQUIRED)
qt_standard_project_setup()
qt_add_qml_module(angorabulanik
    URI org.angoraos.bulanik
    VERSION 1.0
    PLUGIN_TARGET angorabulanik
    SOURCES bulanik.h bulanik.cpp
    OUTPUT_DIRECTORY org/angoraos/bulanik
)
target_link_libraries(angorabulanik PRIVATE Qt6::Core Qt6::Gui Qt6::Qml KF6::WindowSystem)
