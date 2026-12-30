package ma.lab;

import java.util.Optional;
import java.util.NoSuchElementException;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.InjectMocks;
import org.mockito.junit.jupiter.MockitoExtension;
import static org.mockito.Mockito.*;
import static org.junit.jupiter.api.Assertions.*;

@ExtendWith(MockitoExtension.class)
class PricingTest {
    @Mock Catalog catalog;
    @InjectMocks Pricing pricing;

    @ParameterizedTest
    @CsvSource({"1,100","9,900","10,900","100,9000"})
    void discount(int quantity, int expected) {
        when(catalog.price("X")).thenReturn(Optional.of(100));
        assertEquals(expected, pricing.quote("X", quantity).totalCentimes());
        verify(catalog).price("X");
    }

    @Test
    void invalidQuantity() {
        assertThrows(IllegalArgumentException.class, () -> pricing.quote("X", 0));
        assertThrows(IllegalArgumentException.class, () -> pricing.quote("X", 101));
        verifyNoInteractions(catalog);
    }

    @Test
    void unknown() {
        assertThrows(NoSuchElementException.class, () -> pricing.quote("?", 1));
    }
}
