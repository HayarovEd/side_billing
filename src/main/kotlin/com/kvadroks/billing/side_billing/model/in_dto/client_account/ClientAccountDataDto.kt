package com.kvadroks.billing.side_billing.model.in_dto.client_account


data class ClientAccountDataDto(
    val application: Int,
    val billdeliveryname: String,
    val account: com.kvadroks.billing.side_billing.model.in_dto.client_account.AccountDto,
    val usergroups: com.kvadroks.billing.side_billing.model.in_dto.client_account.UserGroupsDto,
    val agreements: List<com.kvadroks.billing.side_billing.model.in_dto.client_account.AgreementDto>
)
