import QtQuick
import Angora

// Dönen bekleme simgesi (MDI "loading")
Simge {
    kod: 0xF0772
    RotationAnimator on rotation { from: 0; to: 360; duration: 900; loops: Animation.Infinite; running: visible }
}
