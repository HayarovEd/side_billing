package com.kvadroks.billing.side_billing.model.out_dto.dto

data class TarifFullDto (
    val tarif: com.kvadroks.billing.side_billing.model.out_dto.dto.Tarif,
    val tariffsSettingsRentAsService: com.kvadroks.billing.side_billing.model.out_dto.dto.TariffsSettingsRentAsService
)