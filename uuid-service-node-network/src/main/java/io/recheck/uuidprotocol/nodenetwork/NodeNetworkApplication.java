package io.recheck.uuidprotocol.nodenetwork;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;



@SpringBootApplication(scanBasePackages = "io.recheck.uuidprotocol")
public class NodeNetworkApplication {

    public static void main(String[] args) {
        SpringApplication.run(NodeNetworkApplication.class, args);
    }

}
