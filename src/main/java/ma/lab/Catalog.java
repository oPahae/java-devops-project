package ma.lab;

import java.util.Map;
import java.util.Optional;
import org.springframework.stereotype.Repository;

@Repository
public class Catalog {
    private final Map<String, Integer> prices = Map.of("JAVA", 12000, "CLOUD", 18000);

    public Optional<Integer> price(String code) {
        return Optional.ofNullable(prices.get(code));
    }
}
