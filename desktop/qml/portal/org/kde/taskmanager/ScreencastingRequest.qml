import QtQuick

// xdg-desktop-portal-kde'nin seçim penceresi canlı önizleme için ister; bizde önizleme yerine simge gösterilir (nodeId 0)
QtObject {
    property int nodeId: 0
    property string outputName
    property var uuid
}
