import QtQuick
import org.angoraos.bulanik as B

// Bulanik.qml'in iç parçası: eklenti modülü yalnız burada içe aktarılır (yoksa yalnız bu dosya yüklenemez)
Item {
    id: ic
    readonly property bool destekleniyor: bk.destekleniyor
    B.Bulanik {
        id: bk
        pencere: ic.parent ? ic.parent.pencere : null
        bolgeler: ic.parent ? ic.parent.bolgeler : []
        yaricap: ic.parent ? ic.parent.yaricap : 0
        etkin: ic.parent ? ic.parent.etkin : false
    }
}
