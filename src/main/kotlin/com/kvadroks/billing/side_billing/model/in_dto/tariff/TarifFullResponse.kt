package com.kvadroks.billing.side_billing.model.in_dto.tariff

data class TarifFullResponse(
    val tariff: com.kvadroks.billing.side_billing.model.in_dto.tariff.TarifResponse,
    val settingsRentAsService: com.kvadroks.billing.side_billing.model.in_dto.tariff.TariffsSettingsRentAsServiceResponse
)
