package ma.lab;

import org.springframework.stereotype.Service;
import java.util.NoSuchElementException;

@Service
public class Pricing {
    private final Catalog catalog;

    public Pricing(Catalog catalog) {
        this.catalog = catalog;
    }

    public record Quote(String code, int quantity, int totalCentimes) {}

    public Quote quote(String code, int quantity) {
        if (quantity < 1 || quantity > 100) {
            throw new IllegalArgumentException("Quantité hors limites");
        }
        int unit = catalog.price(code).orElseThrow(NoSuchElementException::new);
        return new Quote(code, quantity, unit * quantity * (quantity >= 10 ? 90 : 100) / 100);
    }
}
