import Testing
@testable import TallerCore

@Suite struct PlaybackTimeTests {
    @Test func formatoMinutosYSegundos() {
        #expect(PlaybackTime.format(0) == "0:00")
        #expect(PlaybackTime.format(72.9) == "1:12")
        #expect(PlaybackTime.format(188) == "3:08")
    }

    @Test func formatoConHoras() {
        #expect(PlaybackTime.format(3725) == "1:02:05")
    }

    @Test func formatoDeValoresInvalidos() {
        #expect(PlaybackTime.format(-3) == "0:00")
        #expect(PlaybackTime.format(.nan) == "0:00")
        #expect(PlaybackTime.format(.infinity) == "0:00")
    }

    @Test func segundosDesdeFraccionAcotados() {
        #expect(PlaybackTime.seconds(forFraction: 0.5, duration: 188) == 94)
        #expect(PlaybackTime.seconds(forFraction: -0.2, duration: 188) == 0)
        #expect(PlaybackTime.seconds(forFraction: 1.4, duration: 188) == 188)
    }

    @Test func fraccionDesdePosicionAcotada() {
        #expect(PlaybackTime.fraction(position: 47, duration: 188) == 0.25)
        #expect(PlaybackTime.fraction(position: 10, duration: 0) == 0)
        #expect(PlaybackTime.fraction(position: 500, duration: 188) == 1)
        #expect(PlaybackTime.fraction(position: -5, duration: 188) == 0)
    }
}
