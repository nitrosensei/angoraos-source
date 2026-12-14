# Angora pencere çerçevesi, Qt Wayland istemci tarafı (QT_WAYLAND_DECORATION=angora).
# Sunucu tarafı çerçeve çizmeyen bileşik yöneticilerde (mobil: phoc) başka kaynaklı Qt 6 uygulamalarının başlık
# çubuğu: KWin çerçevemizle (desktop/kwin/dekor) aynı ölçüler, soldaki trafik ışıkları, sistemin koyu/açık görünümü.
# Derleme: qt6-base-private-dev qt6-wayland-private-dev (Qt sürümüne sıkı bağlı: Qt güncellenince yeniden derlenir)
cmake_minimum_required(VERSION 3.16)
project(angora-qt-dekor LANGUAGES CXX)
set(CMAKE_AUTOMOC ON)
set(CMAKE_CXX_STANDARD 17)
find_package(Qt6 REQUIRED COMPONENTS Core Gui DBus WaylandClient)
find_package(Qt6WaylandClientPrivate QUIET)
add_library(angora MODULE dekor.cpp)
target_link_libraries(angora PRIVATE Qt6::Core Qt6::Gui Qt6::GuiPrivate Qt6::DBus Qt6::WaylandClient Qt6::WaylandClientPrivate)
set_target_properties(angora PROPERTIES PREFIX "lib" OUTPUT_NAME angora)
