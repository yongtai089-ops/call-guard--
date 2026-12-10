package jp.callguard.app

import org.junit.Assert.assertEquals
import org.junit.Test

class SupabasePublicLookupTest {
    @Test
    fun normalizesDomesticJapaneseNumber() {
        assertEquals("09012345678", SupabasePublicLookup.normalize("090-1234-5678"))
    }

    @Test
    fun normalizesPlus81Number() {
        assertEquals("09012345678", SupabasePublicLookup.normalize("+81 90-1234-5678"))
    }

    @Test
    fun normalizes0081Number() {
        assertEquals("09012345678", SupabasePublicLookup.normalize("0081-90-1234-5678"))
    }

    @Test
    fun normalizes81NumberWithoutPlus() {
        assertEquals("09012345678", SupabasePublicLookup.normalize("81-90-1234-5678"))
    }

    @Test
    fun preservesDomesticLandlinePrefix() {
        assertEquals("0312345678", SupabasePublicLookup.normalize("03-1234-5678"))
    }

    @Test
    fun normalizesFullWidthJapaneseDigits() {
        assertEquals("09012345678", SupabasePublicLookup.normalize("０９０－１２３４－５６７８"))
    }

    @Test
    fun normalizesFullWidthDigitsWithCountryCode() {
        assertEquals("09012345678", SupabasePublicLookup.normalize("＋８１ ９０－１２３４－５６７８"))
    }
}
