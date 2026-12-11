package com.kvadroks.billing.side_billing.model.out_dto.dto


import com.fasterxml.jackson.annotation.JsonIgnoreProperties
import com.fasterxml.jackson.annotation.JsonProperty

@JsonIgnoreProperties(ignoreUnknown = true)
data class ClientAccount(
    @JsonProperty("billDeliveryName")
    val billDeliveryName: String,
    @JsonProperty("account")
    val account: com.kvadroks.billing.side_billing.model.out_dto.dto.Account,
    @JsonProperty("agreements")
    val agreements: List<com.kvadroks.billing.side_billing.model.out_dto.dto.Agreement>
)
