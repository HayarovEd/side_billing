package com.kvadroks.billing.side_billing.model.in_dto.client_vgroup

data class ClientVgroupFullResponse(
    /**
     * Основная информация об учётной записи
     */
    val vGroup: com.kvadroks.billing.side_billing.model.in_dto.client_vgroup.ClientVgroupResponse,

    /**
     * Расписание смены тарифов
     */
    val tarRasp: List<com.kvadroks.billing.side_billing.model.in_dto.client_vgroup.TarifsRaspResponse>,

    /**
     * Сетевые сегменты
     */
    val staff: List<com.kvadroks.billing.side_billing.model.in_dto.client_vgroup.StaffResponse>,

    /**
     * Транспортные адреса
     */
    val macstaff: List<com.kvadroks.billing.side_billing.model.in_dto.client_vgroup.MacStaffResponse>,

    /**
     * Тарифы, доступные для перехода
     */
    val tarstaff: List<com.kvadroks.billing.side_billing.model.in_dto.client_vgroup.TariffsStaffResponse>,

    /**
     * История временного увеличения скорости
     */
    val turboshape: List<com.kvadroks.billing.side_billing.model.in_dto.client_vgroup.TurboShapeResponse>,

    /**
     * Дополнительные поля учётной записи
     */
    val addons: List<com.kvadroks.billing.side_billing.model.in_dto.client_vgroup.VgroupAddonResponse>,

    /**
     * История блокировок
     */
    val blockrasp: List<com.kvadroks.billing.side_billing.model.in_dto.client_vgroup.BlockRaspResponse>,

    /**
     * Адреса учётной записи
     */
    val addresses: List<com.kvadroks.billing.side_billing.model.in_dto.client_vgroup.AddressBriefResponse>
)
