import QtQuick
import org.angoraos.bulanik as B

// PencereYeri.qml'in iç parçası (eklenti modülü yalnız burada içe aktarılır)
Item {
    id: ic
    B.PencereYeri {
        pencere: ic.parent ? ic.parent.pencere : null
        yerler: ic.parent ? ic.parent.yerler : ({})
    }
}
