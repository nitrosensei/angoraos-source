import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// xdg-desktop-portal-kde'nin pencereleri (ekran paylaşımı, uzak denetim, ekran görüntüsü izni) bu bileşenin üstüne
// kurulu. Aslı plasma-workspace paketinde (113 bağımlılık); kurulu olmadığı için pencere açılmıyor, tarayıcıda ve
// Flatpak uygulamalarında ekran paylaşımı sessizce iptal oluyordu. Yalnız portal hizmeti görür (QML_IMPORT_PATH, kur.sh).
Window {
    id: pencere

    default property alias mainItem: kutu.contentItem
    property string iconName
    property string mainText: title
    property string subtitle
    property bool acceptable: true
    property bool bitti: false
    property alias dialogButtonBox: dugmeler
    property alias standardButtons: dugmeler.standardButtons
    property list<QQC2.Action> actions

    signal accept()
    signal reject()

    function present() { show(); raise(); requestActivate() }
    function sonuclandir(kabul) {
        if (bitti) return
        bitti = true
        if (kabul) accept(); else reject()
        close()
    }

    flags: Qt.Dialog
    color: Kirigami.Theme.backgroundColor
    width: Math.max(minimumWidth, 460)
    height: minimumHeight
    minimumWidth: duzen.implicitWidth + 40
    minimumHeight: duzen.implicitHeight + 40
    onClosing: sonuclandir(false)
    onAcceptableChanged: dugmeler.okDugmesi()

    Shortcut { sequence: "Escape"; onActivated: pencere.sonuclandir(false) }

    ColumnLayout {
        id: duzen
        anchors { fill: parent; margins: 20 }
        spacing: 14

        RowLayout {
            spacing: 12
            Kirigami.Icon { source: pencere.iconName; visible: pencere.iconName !== ""; implicitWidth: 36; implicitHeight: 36 }
            ColumnLayout {
                spacing: 2
                Kirigami.Heading { text: pencere.mainText; level: 2; wrapMode: Text.Wrap; Layout.fillWidth: true }
                QQC2.Label { text: pencere.subtitle; visible: text !== ""; wrapMode: Text.Wrap; Layout.fillWidth: true }
            }
        }

        QQC2.Control { id: kutu; padding: 0; Layout.fillWidth: true; Layout.fillHeight: true }

        RowLayout {
            spacing: 8
            Repeater {
                model: pencere.actions
                QQC2.Button { required property QQC2.Action modelData; action: modelData }
            }
            Item { Layout.fillWidth: true }
            // Tek seçimli listede karta tıklamak yeterli: düğme kutusu boş gelir, vazgeçme düğmesi yine görünsün
            QQC2.Button { text: "İptal"; visible: dugmeler.count === 0; onClicked: pencere.sonuclandir(false) }
            QQC2.DialogButtonBox {
                id: dugmeler
                visible: count > 0
                padding: 0
                background: null
                onAccepted: if (pencere.acceptable || standardButtons === QQC2.DialogButtonBox.NoButton) pencere.sonuclandir(true)
                onRejected: pencere.sonuclandir(false)
                function okDugmesi() { const d = standardButton(QQC2.DialogButtonBox.Ok); if (d) d.enabled = pencere.acceptable }
                onStandardButtonsChanged: Qt.callLater(okDugmesi)
            }
        }
    }
}
